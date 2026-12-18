// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint64, externalEbool, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @title ZakuPool — bilateral dark pool with sealed quotes (BSC testnet).
///
/// @notice Two traders submit sealed quotes: side, price and size are all
///         FHE-encrypted. The match check runs entirely on ciphertext; the
///         only values ever decrypted are the verdict, fill price and fill
///         size, and only to the two counterparties.
///
///         Public by design (documented leaks — see docs/THREAT-MODEL.md):
///         - participant addresses, quote existence and timing
///         - "a match happened" (event + consumed flags)
///         - cancellation
///
///         Never public: side, price, size, matched verdict, fill price,
///         fill size.
///
/// @dev    Inherits ZamaBscConfig (chainId 56/97/31337), NOT
///         ZamaEthereumConfig — the Ethereum base reverts on chainId 97.
contract ZakuPool is ZamaBscConfig {
    struct Quote {
        address maker;
        uint64 expiry;
        bool active;
        ebool side; // true = BUY, encrypted
        euint64 price; // encrypted
        euint64 size; // encrypted
    }

    struct Match {
        uint256 quoteA;
        uint256 quoteB;
        ebool matched;
        euint64 fillPrice; // 0 when not matched
        euint64 fillSize; // 0 when not matched
    }

    Quote[] private _quotes;
    Match[] private _matches;

    // --- signed mandate (agent path — see docs/THREAT-MODEL.md §7) ----------
    //
    //      FHE hides the terms; the EIP-712 signature binds them. The maker
    //      encrypts in their own wallet (they know the plaintexts) and signs
    //      the exact handles + expiry; an agent may only RELAY that mandate.
    //      Flip one byte of any handle, the expiry, or the maker → the
    //      signature recovers to someone else → revert. No signature → no
    //      quote through this path.
    //
    //      NOTE (honest limit): the signature binds the CIPHERTEXTS, not
    //      plaintext numbers — the contract cannot read plaintexts. The
    //      maker must therefore sign handles produced by their own wallet's
    //      encryption (the demo shows the plaintext terms next to the
    //      handles at signing time). See §7 for the full threat analysis.
    bytes32 public constant MANDATE_TYPEHASH =
        keccak256("QuoteMandate(address maker,bytes32 side,bytes32 price,bytes32 size,uint64 expiry)");
    bytes32 private constant _EIP712_DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    /// @dev Computed once at deployment: chainId + this contract.
    bytes32 private immutable _DOMAIN_SEPARATOR;

    /// @dev Replay guard: one mandate digest can create exactly one quote.
    mapping(bytes32 => bool) private _usedMandates;

    event QuoteSubmitted(uint256 indexed quoteId, address indexed maker, uint64 expiry);
    event QuoteSubmittedFor(uint256 indexed quoteId, address indexed maker, address indexed agent, uint64 expiry);
    event QuoteCancelled(uint256 indexed quoteId);
    event MatchCreated(uint256 indexed matchId, uint256 indexed quoteA, uint256 indexed quoteB);

    error InvalidQuote();
    error NotMaker();
    error SelfMatch();
    error Expired();
    error Inactive();
    error NoMatch();
    error InvalidSignature();
    error MandateAlreadyUsed();

    constructor() {
        _DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                _EIP712_DOMAIN_TYPEHASH, keccak256(bytes("Zaku")), keccak256(bytes("1")), block.chainid, address(this)
            )
        );
    }

    /// @notice Submit a sealed quote. All terms except expiry are encrypted.
    /// @dev    One input proof covers side, price and size (the Zama SDK
    ///         encrypts several values under a single proof). The proof binds
    ///         each encrypted input to (pool, sender): a front-running
    ///         relayer cannot swap in different values.
    function submitQuote(
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry
    ) external returns (uint256 quoteId) {
        if (expiry <= block.timestamp) revert InvalidQuote();
        quoteId = _storeQuote(msg.sender, side, price, size, inputProof, expiry);
    }

    /// @notice Agent path: submit a quote on behalf of `maker`, authorized
    ///         byte-for-byte by the maker's EIP-712 mandate signature.
    /// @param maker      the trader the quote belongs to (must have signed)
    /// @param side/price/size  the exact handles the maker signed
    /// @param inputProof binds those handles to (pool, msg.sender) — i.e. the
    ///                    maker encrypts with the agent's address as the
    ///                    bound user, so only this agent can relay the proof
    /// @param expiry     the exact expiry the maker signed
    /// @param mandate    EIP-712 signature over QuoteMandate(maker, side,
    ///                    price, size, expiry) with domain (Zaku, 1, chainId,
    ///                    this pool)
    function submitQuoteFor(
        address maker,
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry,
        bytes calldata mandate
    ) external returns (uint256 quoteId) {
        if (maker == address(0) || expiry <= block.timestamp) revert InvalidQuote();
        _consumeMandate(maker, side, price, size, expiry, mandate);
        quoteId = _storeQuote(maker, side, price, size, inputProof, expiry);
        emit QuoteSubmittedFor(quoteId, maker, msg.sender, expiry);
    }

    /// @dev Shared storage tail for both submission paths.
    function _storeQuote(
        address maker,
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry
    ) private returns (uint256 quoteId) {
        // Verifies the proof against msg.sender (the direct caller): for
        // submitQuoteFor that is the agent, which only works if the maker
        // encrypted with the agent's address as the bound user.
        ebool s = FHE.fromExternal(side, inputProof);
        euint64 p = FHE.fromExternal(price, inputProof);
        euint64 z = FHE.fromExternal(size, inputProof);

        // Persistent contract ACL: required to read these handles in the
        // later matchQuotes transaction.
        FHE.allowThis(s);
        FHE.allowThis(p);
        FHE.allowThis(z);

        quoteId = _quotes.length;
        _quotes.push(Quote({maker: maker, expiry: expiry, active: true, side: s, price: p, size: z}));
        emit QuoteSubmitted(quoteId, maker, expiry);
    }

    /// @dev Verify + consume the maker's mandate. Any mismatch in maker,
    ///      handle bytes, or expiry produces a different digest → recover
    ///      fails → revert. A digest can be used exactly once.
    function _consumeMandate(
        address maker,
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        uint64 expiry,
        bytes calldata mandate
    ) private {
        bytes32 structHash = keccak256(
            abi.encode(
                MANDATE_TYPEHASH,
                maker,
                externalEbool.unwrap(side),
                externalEuint64.unwrap(price),
                externalEuint64.unwrap(size),
                expiry
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", _DOMAIN_SEPARATOR, structHash));
        if (_usedMandates[digest]) revert MandateAlreadyUsed();
        if (_recover(digest, mandate) != maker) revert InvalidSignature();
        _usedMandates[digest] = true;
    }

    /// @dev Minimal standard ECDSA: 65-byte sig, low-s only (blocks the
    ///      classic signature-malleability variant), zero-address rejected.
    function _recover(bytes32 digest, bytes calldata mandate) private pure returns (address signer) {
        if (mandate.length != 65) revert InvalidSignature();
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly ("memory-safe") {
            r := calldataload(mandate.offset)
            s := calldataload(add(mandate.offset, 32))
            v := byte(0, calldataload(add(mandate.offset, 64)))
        }
        if (v < 27) v += 27;
        if (v != 27 && v != 28) revert InvalidSignature();
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            revert InvalidSignature();
        }
        signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) revert InvalidSignature();
    }

    /// @notice EIP-712 domain separator (public for wallets/UIs that need
    ///         to build the mandate digest).
    function domainSeparator() external view returns (bytes32) {
        return _DOMAIN_SEPARATOR;
    }

    /// @notice Cancel your own quote. The flag flip is public (documented).
    function cancelQuote(uint256 quoteId) external {
        Quote storage q = _quotes[quoteId];
        if (msg.sender != q.maker) revert NotMaker();
        if (!q.active) revert Inactive();
        q.active = false;
        emit QuoteCancelled(quoteId);
    }

    /// @notice Match two quotes against each other — fully on ciphertext.
    ///
    /// @dev    Permissionless: matching reveals nothing (the verdict is
    ///         ACL'd to the two makers only). Self-matching is blocked to
    ///         prevent wash trades.
    ///
    ///         FHE logic:
    ///         - buyer/seller price assignment via select on encrypted side
    ///         - overlap = buyerPrice >= sellerPrice
    ///         - sides must differ (encrypted XOR)
    ///         - fill = midpoint, size = min, both zeroed when no match
    function matchQuotes(uint256 quoteIdA, uint256 quoteIdB) external returns (uint256 matchId) {
        if (quoteIdA == quoteIdB) revert InvalidQuote();
        Quote storage qa = _quotes[quoteIdA];
        Quote storage qb = _quotes[quoteIdB];
        if (!qa.active || !qb.active) revert Inactive();
        if (qa.maker == qb.maker) revert SelfMatch();
        if (block.timestamp > qa.expiry || block.timestamp > qb.expiry) revert Expired();

        (ebool matched, euint64 fillPrice, euint64 fillSize) = _computeFill(qa, qb);

        // Selective disclosure: contract keeps state, the two makers may
        // decrypt. Never makePubliclyDecryptable — that would leak the fill
        // to the whole chain.
        FHE.allowThis(matched);
        FHE.allowThis(fillPrice);
        FHE.allowThis(fillSize);
        FHE.allow(matched, qa.maker);
        FHE.allow(matched, qb.maker);
        FHE.allow(fillPrice, qa.maker);
        FHE.allow(fillPrice, qb.maker);
        FHE.allow(fillSize, qa.maker);
        FHE.allow(fillSize, qb.maker);

        qa.active = false;
        qb.active = false;

        matchId = _matches.length;
        _matches.push(
            Match({quoteA: quoteIdA, quoteB: quoteIdB, matched: matched, fillPrice: fillPrice, fillSize: fillSize})
        );
        emit MatchCreated(matchId, quoteIdA, quoteIdB);
    }

    /// @dev    All-ciphertext match computation, split out of matchQuotes to
    ///         stay under the legacy codegen stack limit (via-ir overflows
    ///         solc's own stack on this machine — 0xc00000fd).
    ///
    ///         FHE logic:
    ///         - buyer/seller price assignment via select on encrypted side
    ///         - overlap = buyerPrice >= sellerPrice
    ///         - sides must differ (encrypted XOR)
    ///         - fill = midpoint, size = min, both zeroed when no match
    function _computeFill(Quote storage qa, Quote storage qb)
        private
        returns (ebool matched, euint64 fillPrice, euint64 fillSize)
    {
        ebool aIsBuy = qa.side;
        euint64 buyerPrice = FHE.select(aIsBuy, qa.price, qb.price);
        euint64 sellerPrice = FHE.select(aIsBuy, qb.price, qa.price);
        ebool overlap = FHE.ge(buyerPrice, sellerPrice);
        ebool sidesDiffer = FHE.xor(aIsBuy, qb.side);
        matched = FHE.and(sidesDiffer, overlap);

        euint64 midpoint = FHE.div(FHE.add(buyerPrice, sellerPrice), uint64(2));
        fillPrice = FHE.select(matched, midpoint, FHE.asEuint64(0));

        euint64 smallerSize = FHE.select(FHE.le(qa.size, qb.size), qa.size, qb.size);
        fillSize = FHE.select(matched, smallerSize, FHE.asEuint64(0));
    }

    // --- views ---

    function quoteCount() external view returns (uint256) {
        return _quotes.length;
    }

    function matchCount() external view returns (uint256) {
        return _matches.length;
    }

    /// @notice Handles only — decryption is ACL-gated per reader.
    function getQuote(uint256 quoteId)
        external
        view
        returns (address maker, uint64 expiry, bool active, ebool side, euint64 price, euint64 size)
    {
        Quote storage q = _quotes[quoteId];
        return (q.maker, q.expiry, q.active, q.side, q.price, q.size);
    }

    /// @notice Handles only — fill values decrypt for makers alone.
    function getMatch(uint256 matchId)
        external
        view
        returns (uint256 quoteA, uint256 quoteB, ebool matched, euint64 fillPrice, euint64 fillSize)
    {
        Match storage m = _matches[matchId];
        return (m.quoteA, m.quoteB, m.matched, m.fillPrice, m.fillSize);
    }
}
