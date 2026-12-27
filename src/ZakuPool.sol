// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint64, externalEbool, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @dev Minimal view of the confidential settlement token (the Zama cUSDC
///      wrapper on BSC testnet). The pool only ever MOVES ciphertext — it
///      never reads or writes a plaintext amount. The wrapper implements
///      ERC-7984: `setOperator` + `confidentialTransferFrom` let the pool
///      PULL the fill inside `lockSettlement`, which is what makes the
///      lock atomic and its receipt attributable (v6 — docs/THREAT-MODEL.md
///      §6). Note the wrapper's transfer saturates to a no-op on
///      insufficient balance (it returns what actually moved, never
///      reverts) — hence the receipt handle stored by the escrow.
interface IConfidentialToken {
    function confidentialTransfer(address to, euint64 encryptedAmount) external returns (euint64);

    function confidentialTransferFrom(address from, address to, euint64 encryptedAmount) external returns (euint64);
}

/// @title ZakuPool — private RFQ pool with sealed quotes (BSC testnet).
///
/// @notice Traders submit sealed quotes: side, price and size are all
///         FHE-encrypted. Quotes cross bilaterally (matchQuotes) or as a
///         batch (batchCross — every pair in one tx, running remaining in
///         memory). Match computation runs entirely on ciphertext, and
///         nothing decrypts at match time: the verdict and fill stay
///         sealed until BOTH makers call reveal() — consent-to-open. Only
///         then are the verdict, fill price and fill size allowed to the
///         pair.
///
///         Public by design (documented leaks — see docs/THREAT-MODEL.md):
///         - participant addresses, quote existence and timing
///         - "a match was attempted" (event; the verdict stays sealed)
///         - reveal requests and opened matches (post-consent)
///         - cancellation
///
///         Never public: side, price, size, remaining, matched verdict,
///         fill price, fill size — until both makers open the match.
///
///         v8 targeted RFQ: a quote may name ONE counterparty (`counterparty`
///         on the quote, public by design). Only that maker may pair with it;
///         zero means open to anyone. Matching an unnamed pair still ends in
///         consent-to-open, so naming who may match you is what makes consent
///         informed: an open quote can still be probed by an address you did
///         not choose (docs/THREAT-MODEL.md §5.3).
///
/// @dev    Inherits ZamaBscConfig (chainId 56/97/31337), NOT
///         ZamaEthereumConfig — the Ethereum base reverts on chainId 97.
contract ZakuPool is ZamaBscConfig {
    struct Quote {
        address maker;
        uint64 expiry;
        bool active; // maker-controlled: cancel only (matching never flips it)
        address counterparty; // v8 targeted RFQ: zero = open; else only this maker may match
        ebool side; // true = BUY, encrypted
        euint64 price; // encrypted
        euint64 remaining; // encrypted remaining size; consumed on open
    }

    struct Match {
        uint256 quoteA;
        uint256 quoteB;
        ebool matched; // sealed until both makers reveal()
        euint64 fillPrice; // 0 when not matched
        euint64 fillSize; // 0 when not matched
    }

    /// @dev Snapshot of a quote's handles for the batch path. Memory, so
    ///      the running remaining lives only inside one batchCross call:
    ///      later pairs see the allocation earlier pairs already made, and
    ///      no public storage is written at match time.
    struct QView {
        address counterparty;
        ebool side;
        euint64 price;
        euint64 rem;
    }

    /// @dev Cap per batchCross call — at most 15 pairs of FHE work in one
    ///      transaction, so gas stays bounded and testable.
    uint256 public constant MAX_BATCH = 6;

    Quote[] private _quotes;
    Match[] private _matches;

    /// @dev Consent-to-open state: which maker has requested to open a
    ///      match. The fill is allowed to the pair only once both flags
    ///      are set. Public so counterparties (and the demo) can see a
    ///      pending open request.
    mapping(uint256 => mapping(address => bool)) public revealed;

    /// @dev Settlement attestation for the off-chain NGN leg: once a match
    ///      is OPEN (both makers revealed), each maker may attest that the
    ///      off-chain payment settled. The contract cannot verify bank
    ///      transfers — this records MUTUAL confirmation on-chain. The
    ///      attestation never moves funds itself; what it gates is the
    ///      escrow below (release needs BOTH, a refund is blocked by the
    ///      counterparty's claim — docs/THREAT-MODEL.md §5.3 / §6).
    ///      Meaningful only for a crossed fill — the pair knows after
    ///      reveal; confirming a non-crossed match is mutual noise.
    mapping(uint256 => mapping(address => bool)) public settlementConfirmed;

    // --- match-attempt rate limit (tape-spam control — THREAT-MODEL §5.2e) --
    //
    //      Matching stays permissionless, but one address may only attempt
    //      one match tx per MATCH_COOLDOWN seconds (both matchQuotes and
    //      batchCross). Purely time-based: no stake, no allowlist — those
    //      were rejected as scope/appropriateness pre-deadline. Bounded at
    //      1 attempt / 15s / address, cheap enough never to block a human
    //      demo flow.
    uint256 public constant MATCH_COOLDOWN = 15;
    mapping(address => uint256) public lastMatchAt;

    // --- settlement escrow + arbiter (v6 — THREAT-MODEL §6) ---------------
    //
    //      The NGN leg is off-chain and unverifiable on any chain; what the
    //      chain CAN do is hold the crypto side so neither party can take it
    //      alone. Flow (v6): the seller shields USDC into an encrypted
    //      balance and approves this contract as token operator once
    //      (setOperator), then calls lockSettlement with a bond — the pool
    //      PULLS the fill in the same tx (confidentialTransferFrom) and
    //      stores the returned handle as the escrow's receipt: exactly what
    //      actually moved, per match. Release requires BOTH v4 attestations
    //      or an arbiter ruling; the timeout refunds the locker unless the
    //      payer attested (a money-claim freezes refund); a dispute freezes
    //      the timeout until the arbiter rules.
    //
    //      Attribution is BY CONSTRUCTION, not by role (v6 replaced the
    //      arbiter-verified two-step lock):
    //      - the receipt is the pull's own return value: a locker with no
    //        balance pulls zero (the wrapper saturates instead of
    //        reverting), and release/refund spend the RECEIPT — so a fake
    //        lock moves nothing and can never freeze other escrows;
    //      - each match has its OWN escrow (v7): a lock, dispute or
    //        frozen timeout on one match touches nothing else, so a
    //        two-wallet griefer cannot block the pool's other matches;
    //      - the arbiter still rules disputes and voids; rulings are
    //        binary (whole fill one way) — a split would require decrypting
    //        the fill to the arbiter, not in this build;
    //      - dispute-side bonds are roadmap, not built.
    enum EscrowState {
        None, // no escrow for this match
        Locked, // fill + bond held by the pool, window running
        Disputed, // frozen for the arbiter
        Released, // fill went to the counterparty (terminal)
        Refunded, // fill went back to the locker (terminal)
        Voided // lock that pulled nothing; bond slashed to counterparty
    }

    struct Escrow {
        address locker; // maker who locked (bond payer, refund recipient)
        uint64 lockedAt; // window start
        uint256 bond; // tBNB held while locked
        EscrowState state;
        euint64 receipt; // handle of what the pull actually moved (v6)
    }

    /// @dev matchId => escrow. The auto-getter returns the fields
    ///      flattened (state as uint8, receipt as bytes32) — the demo
    ///      reads it directly.
    mapping(uint256 => Escrow) public escrows;

    /// @dev Arbiter: rules disputes, voids fake locks. Trusted role —
    ///      liveness and honest ruling are assumed, stated openly.
    address public immutable ARBITER;

    /// @dev Confidential settlement token (cUSDC wrapper) — the fill moves
    ///      through it at release / refund / arbitrate.
    address public immutable TOKEN;

    /// @dev Seconds from lock to refund-eligible. A deployment parameter:
    ///      the demo deploys with 60s so the refund path is watchable live;
    ///      production would deploy 48–72h. Never auto-fires — someone
    ///      must call refundSettlement.
    uint64 public immutable SETTLE_WINDOW;

    /// @dev Bond posted by the locker on lock: returned on release,
    ///      refund or ruling-for-locker; slashed to the counterparty if
    ///      the arbiter voids a fake lock.
    uint256 public constant LOCK_BOND = 0.0005 ether;

    /// @dev Encrypted price ceiling at the 1e6 price scale: 1e12 =
    ///      1,000,000 NGN/USDT, absurd for a real quote. Clamped at
    ///      submit with an encrypted select (v6), so buyer+seller <=
    ///      2e12 and the midpoint sum (buyer+seller)/2 can never
    ///      overflow euint64: FHE.add is modular, and an unclamped max
    ///      bid wrapped a 1590 ask down to a 794 fill (audit finding 3).
    uint64 public constant MAX_PRICE = 1e12;

    // --- signed mandate (agent path — see docs/THREAT-MODEL.md §7) ----------
    //
    //      FHE hides the terms; the EIP-712 signature binds them. The maker
    //      encrypts in their own wallet (they know the plaintexts) and signs
    //      the exact handles + expiry (v8 also binds the named counterparty);
    //      an agent may only RELAY that mandate.
    //      Flip one byte of any handle, the expiry, the counterparty, or the
    //      maker → the signature recovers to someone else → revert. No
    //      signature → no quote through this path.
    //
    //      NOTE (honest limit): the signature binds the CIPHERTEXTS, not
    //      plaintext numbers — the contract cannot read plaintexts. The
    //      maker must therefore sign handles produced by their own wallet's
    //      encryption (the demo shows the plaintext terms next to the
    //      handles at signing time). See §7 for the full threat analysis.
    bytes32 public constant MANDATE_TYPEHASH = keccak256(
        "QuoteMandate(address maker,address counterparty,bytes32 side,bytes32 price,bytes32 size,uint64 expiry)"
    );
    bytes32 private constant _EIP712_DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    /// @dev Computed once at deployment: chainId + this contract.
    bytes32 private immutable _DOMAIN_SEPARATOR;

    /// @dev Replay guard: one mandate digest can create exactly one quote.
    mapping(bytes32 => bool) private _usedMandates;

    event QuoteSubmitted(uint256 indexed quoteId, address indexed maker, uint64 expiry, address counterparty);
    event QuoteSubmittedFor(
        uint256 indexed quoteId, address indexed maker, address indexed agent, uint64 expiry, address counterparty
    );
    event QuoteCancelled(uint256 indexed quoteId);
    event MatchCreated(uint256 indexed matchId, uint256 indexed quoteA, uint256 indexed quoteB);
    event RevealRequested(uint256 indexed matchId, address indexed maker);
    event MatchOpened(uint256 indexed matchId);
    event SettlementConfirmed(uint256 indexed matchId, address indexed party);
    event SettlementCompleted(uint256 indexed matchId);
    event SettlementLocked(uint256 indexed matchId, address indexed locker);
    event SettlementDisputed(uint256 indexed matchId, address indexed by);
    event SettlementReleased(uint256 indexed matchId, address indexed to, address bondTo);
    event SettlementRefunded(uint256 indexed matchId, address indexed to, address bondTo);
    event SettlementArbitrated(uint256 indexed matchId, bool releaseToCounterparty, address to);
    event SettlementVoided(uint256 indexed matchId, address bondTo);

    error InvalidQuote();
    error InvalidCounterparty();
    error CounterpartyNotAllowed();
    error NotMaker();
    error SelfMatch();
    error Expired();
    error Inactive();
    error AlreadyRevealed();
    error NotOpened();
    error AlreadyConfirmed();
    error MatchRateLimited();
    error InvalidSignature();
    error MandateAlreadyUsed();
    error BatchTooLarge();
    error InvalidConfig();
    error InvalidMatch();
    error EscrowExists();
    error EscrowNotActive();
    error EscrowNotLocked();
    error WindowNotExpired();
    error SettlementIncomplete();
    error MutualAttested();
    error PayerClaimed();
    error NotArbiter();
    error WrongBond();
    error BondTransferFailed();

    constructor(address arbiter_, address token_, uint64 settleWindow_) {
        if (arbiter_ == address(0) || token_ == address(0) || settleWindow_ == 0) revert InvalidConfig();
        ARBITER = arbiter_;
        TOKEN = token_;
        SETTLE_WINDOW = settleWindow_;
        _DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                _EIP712_DOMAIN_TYPEHASH, keccak256(bytes("Zaku")), keccak256(bytes("1")), block.chainid, address(this)
            )
        );
    }

    /// @notice Submit a sealed quote, open to any counterparty (v5 ABI —
    ///         forwards to the v8 path with counterparty = zero).
    function submitQuote(
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry
    ) external returns (uint256 quoteId) {
        quoteId = _submitQuote(side, price, size, inputProof, expiry, address(0));
    }

    /// @notice Submit a sealed quote. All terms except expiry and the
    ///         optional counterparty are encrypted.
    /// @param counterparty v8 targeted RFQ: the one maker allowed to match
    ///                    this quote, or address(0) for open to anyone.
    ///                    Public by design (it is the RFQ recipient).
    /// @dev    One input proof covers side, price and size (the Zama SDK
    ///         encrypts several values under a single proof). The proof binds
    ///         each encrypted input to (pool, sender): a front-running
    ///         relayer cannot swap in different values.
    function submitQuote(
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry,
        address counterparty
    ) external returns (uint256 quoteId) {
        quoteId = _submitQuote(side, price, size, inputProof, expiry, counterparty);
    }

    function _submitQuote(
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry,
        address counterparty
    ) private returns (uint256 quoteId) {
        if (expiry <= block.timestamp) revert InvalidQuote();
        if (counterparty == msg.sender) revert InvalidCounterparty();
        quoteId = _storeQuote(msg.sender, side, price, size, inputProof, expiry, counterparty);
    }

    /// @notice Agent path: submit a quote on behalf of `maker`, authorized
    ///         byte-for-byte by the maker's EIP-712 mandate signature.
    /// @param maker      the trader the quote belongs to (must have signed)
    /// @param side/price/size  the exact handles the maker signed
    /// @param inputProof binds those handles to (pool, msg.sender) — i.e. the
    ///                    maker encrypts with the agent's address as the
    ///                    bound user, so only this agent can relay the proof
    /// @param expiry     the exact expiry the maker signed
    /// @param counterparty the exact named counterparty the maker signed
    ///                    (address(0) = open)
    /// @param mandate    EIP-712 signature over QuoteMandate(maker,
    ///                    counterparty, side, price, size, expiry) with domain
    ///                    (Zaku, 1, chainId, this pool)
    function submitQuoteFor(
        address maker,
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry,
        address counterparty,
        bytes calldata mandate
    ) external returns (uint256 quoteId) {
        if (maker == address(0) || expiry <= block.timestamp) revert InvalidQuote();
        if (counterparty == maker) revert InvalidCounterparty();
        _consumeMandate(maker, counterparty, side, price, size, expiry, mandate);
        quoteId = _storeQuote(maker, side, price, size, inputProof, expiry, counterparty);
        emit QuoteSubmittedFor(quoteId, maker, msg.sender, expiry, counterparty);
    }

    /// @dev Shared storage tail for both submission paths.
    function _storeQuote(
        address maker,
        externalEbool side,
        externalEuint64 price,
        externalEuint64 size,
        bytes calldata inputProof,
        uint64 expiry,
        address counterparty
    ) private returns (uint256 quoteId) {
        // Verifies the proof against msg.sender (the direct caller): for
        // submitQuoteFor that is the agent, which only works if the maker
        // encrypted with the agent's address as the bound user.
        ebool s = FHE.fromExternal(side, inputProof);
        euint64 p = FHE.fromExternal(price, inputProof);
        euint64 z = FHE.fromExternal(size, inputProof);

        // v6 price clamp: bound the ENCRYPTED price at submit so the
        // midpoint sum (buyer+seller) can never overflow euint64 —
        // FHE.add is modular, and an unclamped max bid wrapped a 1590
        // ask down to a 794 fill (audit finding 3). One le + one select
        // per submission (never on the match path), and the mandate
        // binds the raw external handle verified above — clamping the
        // derived handle cannot affect signature checks.
        p = FHE.select(FHE.le(p, FHE.asEuint64(MAX_PRICE)), p, FHE.asEuint64(MAX_PRICE));

        // Persistent contract ACL: required to read these handles in the
        // later matchQuotes transaction. The maker additionally keeps a
        // read grant on their own remaining size — their own terms (the
        // demo displays them on-chain); no third party gains anything.
        FHE.allowThis(s);
        FHE.allowThis(p);
        FHE.allowThis(z);
        FHE.allow(z, maker);

        quoteId = _quotes.length;
        _quotes.push(
            Quote({
                maker: maker, expiry: expiry, active: true, counterparty: counterparty, side: s, price: p, remaining: z
            })
        );
        emit QuoteSubmitted(quoteId, maker, expiry, counterparty);
    }

    /// @dev Verify + consume the maker's mandate. Any mismatch in maker,
    ///      counterparty, handle bytes, or expiry produces a different
    ///      digest → recover fails → revert. A digest can be used exactly once.
    function _consumeMandate(
        address maker,
        address counterparty,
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
                counterparty,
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

    /// @notice Record a match attempt between two quotes — fully on
    ///         ciphertext. Reveals NOTHING: the verdict and fill are sealed
    ///         until both makers call reveal().
    ///
    /// @dev    Permissionless by design: anyone may pair quotes, but a
    ///         forced pairing is harmless — the caller learns nothing and
    ///         neither quote's public state changes (no burn: `active` only
    ///         ever flips on cancel). Self-matching is blocked to prevent
    ///         wash trades. v8 targeted RFQ: a quote that named a
    ///         counterparty can only be paired with that maker — any other
    ///         pairing reverts CounterpartyNotAllowed (the name is public).
    ///
    ///         FHE logic:
    ///         - buyer/seller price assignment via select on encrypted side
    ///         - overlap = buyerPrice >= sellerPrice
    ///         - sides must differ (encrypted XOR)
    ///         - both quotes must still carry encrypted remaining size
    ///         - fill = midpoint, size = min(remaining), zeroed when no match
    function matchQuotes(uint256 quoteIdA, uint256 quoteIdB) external returns (uint256 matchId) {
        _enforceMatchRate();
        if (quoteIdA == quoteIdB) revert InvalidQuote();
        Quote storage qa = _quotes[quoteIdA];
        Quote storage qb = _quotes[quoteIdB];
        if (!qa.active || !qb.active) revert Inactive();
        if (qa.maker == qb.maker) revert SelfMatch();
        if (qa.counterparty != address(0) && qa.counterparty != qb.maker) revert CounterpartyNotAllowed();
        if (qb.counterparty != address(0) && qb.counterparty != qa.maker) revert CounterpartyNotAllowed();
        if (block.timestamp > qa.expiry || block.timestamp > qb.expiry) revert Expired();

        (ebool matched, euint64 fillPrice, euint64 fillSize) = _computeFill(qa, qb);

        // The contract keeps the handles (needed in reveal()); NO maker
        // grant happens here — that is exactly what makes a forced match
        // harmless. Never makePubliclyDecryptable — that would leak the
        // fill to the whole chain.
        FHE.allowThis(matched);
        FHE.allowThis(fillPrice);
        FHE.allowThis(fillSize);

        matchId = _matches.length;
        _matches.push(
            Match({quoteA: quoteIdA, quoteB: quoteIdB, matched: matched, fillPrice: fillPrice, fillSize: fillSize})
        );
        emit MatchCreated(matchId, quoteIdA, quoteIdB);
    }

    /// @notice Cross an entire selection of sealed quotes in ONE transaction:
    ///         every distinct pair in `quoteIds` is evaluated on ciphertext
    ///         against a running remaining held in memory, so one quote can
    ///         fill across several counterparties (100 -> 60 + 40) and can
    ///         never over-fill (never 80 + 80).
    ///
    /// @dev    Permissionless like matchQuotes: a forced batch reveals
    ///         nothing and writes no public state at match time (the running
    ///         remaining lives in memory only). Same-maker pairs are skipped
    ///         — addresses are public, so skipping leaks nothing — and pairs
    ///         blocked by a quote's named counterparty (v8 targeted RFQ) are
    ///         skipped too. If NO pair is eligible the call reverts:
    ///         CounterpartyNotAllowed when cross-maker pairs existed but all
    ///         were blocked by a name, SelfMatch when every pair was
    ///         same-maker. Duplicate, unknown, inactive or expired IDs revert
    ///         BEFORE any pair is built (all public state).
    ///
    ///         Each resulting match is consent-gated exactly as before: both
    ///         makers must call reveal(), one match at a time.
    ///         No uniform clearing price — every fill is its own pair's
    ///         midpoint. Price-priority allocation needs encrypted sorting
    ///         (= a matching engine) and stays out of scope.
    function batchCross(uint256[] calldata quoteIds) external {
        _enforceMatchRate();
        if (quoteIds.length < 2) revert InvalidQuote();
        if (quoteIds.length > MAX_BATCH) revert BatchTooLarge();

        (QView[] memory qv, address[] memory mk) = _snapshotQuotes(quoteIds);

        uint256 base = _matches.length;
        bool sawCrossMaker = false;
        for (uint256 i = 0; i < quoteIds.length; i++) {
            for (uint256 j = i + 1; j < quoteIds.length; j++) {
                if (mk[i] == mk[j]) continue;
                sawCrossMaker = true;
                if (qv[i].counterparty != address(0) && qv[i].counterparty != mk[j]) continue;
                if (qv[j].counterparty != address(0) && qv[j].counterparty != mk[i]) continue;
                _batchPair(qv[i], qv[j], quoteIds[i], quoteIds[j]);
            }
        }
        if (_matches.length == base) {
            if (sawCrossMaker) revert CounterpartyNotAllowed();
            revert SelfMatch();
        }
    }

    /// @dev Public-state snapshot for batchCross: validates every ID once
    ///      (dup / inactive / expired revert here, before any pair exists)
    ///      and copies the handles the pair loop works on.
    function _snapshotQuotes(uint256[] calldata quoteIds)
        private
        view
        returns (QView[] memory qv, address[] memory mk)
    {
        uint256 n = quoteIds.length;
        qv = new QView[](n);
        mk = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 id = quoteIds[i];
            for (uint256 j = 0; j < i; j++) {
                if (quoteIds[j] == id) revert InvalidQuote();
            }
            Quote storage q = _quotes[id];
            if (!q.active) revert Inactive();
            if (block.timestamp > q.expiry) revert Expired();
            qv[i] = QView({counterparty: q.counterparty, side: q.side, price: q.price, rem: q.remaining});
            mk[i] = q.maker;
        }
    }

    /// @notice Consent-to-open: both makers must call this before anything
    ///         decrypts. The first call only records intent (public — the
    ///         caller chose to reveal); when the second maker calls, the
    ///         verdict and fill are allowed to both makers and each quote's
    ///         encrypted remaining size is decremented.
    ///
    /// @dev    This is the anti-pinging control: anyone can force a match
    ///         attempt, but a forced pair learns NOTHING — not even the
    ///         side — until the victim chooses to open it, seeing the
    ///         counterparty's address in MatchCreated first. Informed
    ///         consent, on-chain, per match.
    function reveal(uint256 matchId) external {
        Match storage m = _matches[matchId];
        Quote storage qa = _quotes[m.quoteA];
        Quote storage qb = _quotes[m.quoteB];

        // v7: consent is only valid while both quotes are live. A cancelled
        // or expired quote can no longer be completed by the second maker,
        // so a first reveal cannot be held open until the price suits it.
        if (!qa.active || !qb.active) revert Inactive();
        if (block.timestamp > qa.expiry || block.timestamp > qb.expiry) revert Expired();

        bool isA = msg.sender == qa.maker;
        bool isB = msg.sender == qb.maker;
        if (!isA && !isB) revert NotMaker();
        if (revealed[matchId][msg.sender]) revert AlreadyRevealed();
        revealed[matchId][msg.sender] = true;
        emit RevealRequested(matchId, msg.sender);

        address other = isA ? qb.maker : qa.maker;
        if (!revealed[matchId][other]) return;

        // v6 cross-match cap: matchQuotes never touches storage
        // remaining (consumption is saturating and happens HERE), so
        // one quote can back several open matches. Clamp this match's
        // fill to what BOTH quotes can still deliver right now, BEFORE
        // any grant leaves the contract — the handle is contract-only
        // until the allows below, so replacing it leaks nothing (audit
        // finding 5: two matches could each claim a full size while
        // remaining was already 0; now the first open takes what is
        // left and the second is clamped to the rest). matched is
        // re-derived so an exhausted quote opens as no-match, fill 0.
        euint64 cap = FHE.select(FHE.le(qa.remaining, qb.remaining), qa.remaining, qb.remaining);
        m.fillSize = FHE.select(FHE.le(m.fillSize, cap), m.fillSize, cap);
        m.matched = FHE.and(m.matched, FHE.gt(m.fillSize, FHE.asEuint64(0)));
        FHE.allowThis(m.fillSize);
        FHE.allowThis(m.matched);

        // Both consented: selective disclosure to the pair. Never
        // makePubliclyDecryptable.
        FHE.allow(m.matched, qa.maker);
        FHE.allow(m.matched, qb.maker);
        FHE.allow(m.fillPrice, qa.maker);
        FHE.allow(m.fillPrice, qb.maker);
        FHE.allow(m.fillSize, qa.maker);
        FHE.allow(m.fillSize, qb.maker);

        // Consume the fill from each quote's encrypted remaining size.
        // Saturating: a fill larger than what is left consumes nothing, so
        // a stale pending match cannot over-spend an already-consumed quote.
        // (Each match's both-makers branch runs exactly once — the revealed
        // flags above are set first and never unset — so a batch that puts
        // several matches on one quote still consumes each fill once.)
        qa.remaining = _consumeRemaining(qa.remaining, m.fillSize, qa.maker);
        qb.remaining = _consumeRemaining(qb.remaining, m.fillSize, qb.maker);

        emit MatchOpened(matchId);
    }

    /// @notice Settlement attestation: the maker of either side of an OPEN
    ///         match records that the off-chain NGN leg settled. When both
    ///         sides have confirmed, SettlementCompleted fires — a public,
    ///         on-chain record of mutual settlement confirmation.
    ///
    /// @dev    Honest limits (docs/THREAT-MODEL.md §5.3): the contract
    ///         cannot see bank transfers, so this attests — it does not
    ///         enforce. Requires the match to be open (both reveals) so a
    ///         party can only attest to a fill it was allowed to see.
    ///         One confirmation per party per match.
    function confirmSettlement(uint256 matchId) external {
        Match storage m = _matches[matchId];
        Quote storage qa = _quotes[m.quoteA];
        Quote storage qb = _quotes[m.quoteB];

        bool isA = msg.sender == qa.maker;
        bool isB = msg.sender == qb.maker;
        if (!isA && !isB) revert NotMaker();
        if (!revealed[matchId][qa.maker] || !revealed[matchId][qb.maker]) revert NotOpened();
        if (settlementConfirmed[matchId][msg.sender]) revert AlreadyConfirmed();

        settlementConfirmed[matchId][msg.sender] = true;
        emit SettlementConfirmed(matchId, msg.sender);
        if (settlementConfirmed[matchId][qa.maker] && settlementConfirmed[matchId][qb.maker]) {
            emit SettlementCompleted(matchId);
        }
    }

    /// @notice True once BOTH makers have attested to settling this match.
    ///         (Demo/UI convenience — the raw flags are the public
    ///         `settlementConfirmed` getters.)
    ///         `public` (not `external`) so the escrow paths below can read
    ///         it internally — an external self-call would be a wasteful
    ///         re-entrant jump through the dispatcher.
    function settlementComplete(uint256 matchId) public view returns (bool) {
        Match storage m = _matches[matchId];
        return
            settlementConfirmed[matchId][_quotes[m.quoteA].maker]
                && settlementConfirmed[matchId][_quotes[m.quoteB].maker];
    }

    // ---------------------------------------------------------------- escrow
    //
    //      The NGN leg of a P2P trade happens in a bank app and no chain
    //      can see it. What the chain CAN do is hold the crypto side so
    //      neither party can take it alone. These six functions are the
    //      whole state machine (THREAT-MODEL §6):
    //
    //        lock  → Locked    (pool PULLS the fill; bond posted,
    //                          window running)
    //        release → Released  (both v4 attestations, or the arbiter)
    //        refund  → Refunded  (window elapsed, nobody claims payment)
    //        dispute → Disputed  (timeout frozen, arbiter must rule)
    //        arbitrate → Released | Refunded   (arbiter only, binary)
    //        void    → Voided    (arbiter: lock that pulled nothing)
    //
    //      Terminal states never reopen; each match has its own escrow, so
    //      nothing about one match's lock, dispute or timeout touches another.

    /// @notice Post the lock bond and PULL the fill, atomically (v6).
    ///         The seller must have approved this contract as token
    ///         operator (`token.setOperator(pool, until)` — the demo
    ///         sends it once, gated on `isOperator`) and must hold the
    ///         fill: `confidentialTransferFrom` moves it into the pool
    ///         in THIS transaction and returns the handle of what
    ///         actually moved, stored as `escrows[matchId].receipt`.
    ///         There is no separate transfer step to front-run and no
    ///         role verifying it — attribution is the pull's own return
    ///         value (THREAT-MODEL §6.2).
    ///
    /// @dev    Guards, in order: exact bond, match exists, no escrow already
    ///         on this match (so re-locking the same match says so), caller
    ///         is one of the two makers, and both consented to open (only
    ///         then does the capped fill handle exist — the second reveal
    ///         clamps it). Sides are encrypted, so the contract cannot tell
    ///         WHICH maker is the seller — the locker is whoever holds the
    ///         crypto and pulls it. The wrapper saturates instead of
    ///         reverting on a short balance: a locker with nothing pulls a
    ///         zero receipt, which release/refund then spend harmlessly
    ///         (moves nothing, closes only its own match).
    function lockSettlement(uint256 matchId) external payable {
        if (msg.value != LOCK_BOND) revert WrongBond();
        if (matchId >= _matches.length) revert InvalidMatch();
        if (escrows[matchId].state != EscrowState.None) revert EscrowExists();

        (address makerA, address makerB) = _matchMakers(matchId);
        if (msg.sender != makerA && msg.sender != makerB) revert NotMaker();
        if (!revealed[matchId][makerA] || !revealed[matchId][makerB]) revert NotOpened();

        // The pull: the pool must be allowed on the fill handle
        // (allowThis at match time; re-granted to the token here) and
        // be the locker's operator. The returned handle IS the
        // receipt — the wrapper saturates to 0 on a short balance, so
        // this never reverts for lack of funds and never records more
        // than actually moved.
        euint64 fillSize = _matches[matchId].fillSize;
        FHE.allow(fillSize, TOKEN);
        euint64 receipt = IConfidentialToken(TOKEN).confidentialTransferFrom(msg.sender, address(this), fillSize);

        escrows[matchId] = Escrow({
            locker: msg.sender,
            lockedAt: uint64(block.timestamp),
            bond: msg.value,
            state: EscrowState.Locked,
            receipt: receipt
        });
        // Both makers can read what was actually pulled: the buyer
        // checks it against the fill before paying fiat, and disputes
        // if it came up short.
        FHE.allow(receipt, makerA);
        FHE.allow(receipt, makerB);

        emit SettlementLocked(matchId, msg.sender);
    }

    /// @notice Permissionless once BOTH makers have attested that the
    ///         off-chain leg settled: the fill goes to the counterparty and
    ///         the bond goes back to the locker.
    function releaseSettlement(uint256 matchId) external {
        if (escrows[matchId].state != EscrowState.Locked) revert EscrowNotLocked();
        if (!settlementComplete(matchId)) revert SettlementIncomplete();
        _resolve(matchId, false);
    }

    /// @notice Permissionless refund once the settlement window has elapsed
    ///         with nobody claiming the trade happened. Two guards stop a
    ///         locker from taking the fill back after the counterparty has
    ///         already claimed payment: mutual attestation, and the
    ///         counterparty's own attestation (the NGN payer's claim).
    ///
    /// @dev    Never auto-fires — someone must call it. The window is a
    ///         deployment parameter: 60s in the demo so the path is
    ///         watchable, 48–72h in production.
    function refundSettlement(uint256 matchId) external {
        Escrow storage e = escrows[matchId];
        if (e.state != EscrowState.Locked) revert EscrowNotLocked();
        if (block.timestamp < uint256(e.lockedAt) + SETTLE_WINDOW) revert WindowNotExpired();
        if (settlementComplete(matchId)) revert MutualAttested();
        if (settlementConfirmed[matchId][_counterparty(matchId, e.locker)]) revert PayerClaimed();
        _resolve(matchId, true);
    }

    /// @notice A maker freezes the escrow: from here the window no longer
    ///         matters and only an arbiter ruling ends it. This is how the
    ///         counterparty stops a refund they believe is wrong, and how
    ///         the locker stops a release they believe is wrong.
    function disputeSettlement(uint256 matchId) external {
        if (escrows[matchId].state != EscrowState.Locked) revert EscrowNotLocked();
        (address makerA, address makerB) = _matchMakers(matchId);
        if (msg.sender != makerA && msg.sender != makerB) revert NotMaker();
        escrows[matchId].state = EscrowState.Disputed;
        emit SettlementDisputed(matchId, msg.sender);
    }

    /// @notice Arbiter ruling on a Locked or Disputed escrow. BINARY ONLY:
    ///         the whole fill goes one way (THREAT-MODEL §6.3). A split
    ///         ruling would require decrypting the fill to the arbiter,
    ///         which this build does not do.
    function arbitrate(uint256 matchId, bool releaseToCounterparty) external {
        if (msg.sender != ARBITER) revert NotArbiter();
        Escrow storage e = escrows[matchId];
        if (e.state != EscrowState.Locked && e.state != EscrowState.Disputed) revert EscrowNotLocked();
        emit SettlementArbitrated(matchId, releaseToCounterparty, e.locker);
        _resolve(matchId, !releaseToCounterparty);
    }

    /// @notice Arbiter verdict that the lock pulled nothing real: the
    ///         bond is slashed to the counterparty and this match closes.
    ///
    /// @dev    Moves NO fill on purpose. With v6 a zero-receipt lock can
    ///         already resolve itself through release/refund (both spend
    ///         the receipt), so this is a safety net for a lock the
    ///         parties will not resolve — NOT the only unblock. Voiding
    ///         a lock that DID pull tokens would strand them, so in that
    ///         case the arbiter must `arbitrate` instead; that trusted-
    ///         role mistake is stated plainly in THREAT-MODEL §6.2.
    function voidEscrow(uint256 matchId) external {
        if (msg.sender != ARBITER) revert NotArbiter();
        Escrow storage e = escrows[matchId];
        if (e.state != EscrowState.Locked && e.state != EscrowState.Disputed) revert EscrowNotLocked();

        address bondTo = _counterparty(matchId, e.locker);
        uint256 bond = e.bond;
        e.state = EscrowState.Voided;

        _returnBond(bondTo, bond);
        emit SettlementVoided(matchId, bondTo);
    }

    /// @dev Terminal transition: state first, then the fill, then the bond
    ///      — so a re-entrant receiver of either finds the escrow closed
    ///      (EscrowNotLocked) and cannot re-enter.
    function _resolve(uint256 matchId, bool refund) private {
        Escrow storage e = escrows[matchId];
        address locker = e.locker;
        address fillTo = refund ? locker : _counterparty(matchId, locker);
        uint256 bond = e.bond;

        e.state = refund ? EscrowState.Refunded : EscrowState.Released;

        _sendFill(matchId, fillTo);
        _returnBond(locker, bond);

        if (refund) emit SettlementRefunded(matchId, fillTo, locker);
        else emit SettlementReleased(matchId, fillTo, locker);
    }

    /// @dev Move the escrow's RECEIPT — the handle the pull returned at
    ///      lock time, i.e. exactly what actually entered the pool for
    ///      THIS match — from this contract to `to`.
    ///
    ///      v6: never the computed fillSize and never the pool's
    ///      aggregate balance — those were the audit's theft vector (a
    ///      fake lock debited someone else's in-flight deposit). The
    ///      receipt is per-match by construction: a zero receipt moves
    ///      zero, a short receipt moves what arrived, and no escrow can
    ///      ever spend another's funds. The wrapper granted the pool a
    ///      persistent allow on the receipt when it arrived (`to` in
    ///      `_update`), so the pool can re-grant to the token here.
    function _sendFill(uint256 matchId, address to) private {
        euint64 receipt = escrows[matchId].receipt;
        FHE.allow(receipt, TOKEN);
        IConfidentialToken(TOKEN).confidentialTransfer(to, receipt);
    }

    function _returnBond(address to, uint256 amount) private {
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert BondTransferFailed();
    }

    function _matchMakers(uint256 matchId) private view returns (address makerA, address makerB) {
        Match storage m = _matches[matchId];
        makerA = _quotes[m.quoteA].maker;
        makerB = _quotes[m.quoteB].maker;
    }

    function _counterparty(uint256 matchId, address who) private view returns (address) {
        (address makerA, address makerB) = _matchMakers(matchId);
        return who == makerA ? makerB : makerA;
    }

    /// @dev Per-address cooldown for match attempts (matchQuotes and
    ///      batchCross). The `lastMatchAt != 0` guard treats "never
    ///      matched" as always allowed regardless of timestamp. State is
    ///      written before validation; a revert below rolls it back, and a
    ///      rate-limited caller correctly gets MatchRateLimited first.
    function _enforceMatchRate() private {
        uint256 last = lastMatchAt[msg.sender];
        if (last != 0 && block.timestamp < last + MATCH_COOLDOWN) revert MatchRateLimited();
        lastMatchAt[msg.sender] = block.timestamp;
    }

    /// @dev remaining -= fill, never below zero. Clamp the fill first,
    ///      then subtract — FHE.sub is modular, so the clamp must happen
    ///      before it. The new handle is re-granted to the contract (future
    ///      matches read it) and to the maker (their own remaining view).
    function _consumeRemaining(euint64 remaining, euint64 fill, address maker) private returns (euint64) {
        euint64 clamped = FHE.select(FHE.le(fill, remaining), fill, FHE.asEuint64(0));
        euint64 afterFill = FHE.sub(remaining, clamped);
        FHE.allowThis(afterFill);
        FHE.allow(afterFill, maker);
        return afterFill;
    }

    /// @dev Shared fill math for one pair. Inputs are memory snapshots:
    ///      matchQuotes passes a fresh pair; batchCross passes its RUNNING
    ///      copies (memory structs share references, so the caller's rem
    ///      updates as allocation proceeds). Split out of matchQuotes to
    ///      stay under the legacy codegen stack limit (via-ir overflows
    ///      solc's own stack on this machine — 0xc00000fd).
    ///
    ///      FHE logic:
    ///      - buyer/seller price assignment via select on encrypted side
    ///      - overlap = buyerPrice >= sellerPrice
    ///      - sides must differ (encrypted XOR)
    ///      - both quotes must still carry encrypted remaining size
    ///      - fill = midpoint, size = min(remaining), zeroed when no match
    function _fillPair(QView memory a, QView memory b)
        private
        returns (ebool matched, euint64 fillPrice, euint64 fillSize)
    {
        ebool aIsBuy = a.side;
        euint64 buyerPrice = FHE.select(aIsBuy, a.price, b.price);
        euint64 sellerPrice = FHE.select(aIsBuy, b.price, a.price);
        ebool overlap = FHE.ge(buyerPrice, sellerPrice);
        ebool sidesDiffer = FHE.xor(aIsBuy, b.side);
        ebool bothRem = FHE.and(FHE.gt(a.rem, FHE.asEuint64(0)), FHE.gt(b.rem, FHE.asEuint64(0)));
        matched = FHE.and(FHE.and(sidesDiffer, overlap), bothRem);

        // midpoint = (buyer+seller)/2 — shift-by-1 is exact integer
        // halving (same result as div 2) at a fraction of the HCU cost,
        // which is what keeps a full batch inside the per-tx HCU cap
        euint64 midpoint = FHE.shr(FHE.add(buyerPrice, sellerPrice), uint8(1));
        fillPrice = FHE.select(matched, midpoint, FHE.asEuint64(0));

        euint64 smallerSize = FHE.select(FHE.le(a.rem, b.rem), a.rem, b.rem);
        fillSize = FHE.select(matched, smallerSize, FHE.asEuint64(0));
    }

    /// @dev Storage wrapper for the single-pair path — v2 semantics,
    ///      unchanged: one pair, one fill, no running remaining.
    function _computeFill(Quote storage qa, Quote storage qb)
        private
        returns (ebool matched, euint64 fillPrice, euint64 fillSize)
    {
        return _fillPair(
            QView({counterparty: address(0), side: qa.side, price: qa.price, rem: qa.remaining}),
            QView({counterparty: address(0), side: qb.side, price: qb.price, rem: qb.remaining})
        );
    }

    /// @dev One pair inside a batch. Fills against the RUNNING snapshots,
    ///      then writes the decremented rem back into the caller's memory
    ///      structs, so the next pair in the batch sees this allocation —
    ///      the running remaining is what makes 100 fill 60 + 40 (never
    ///      80 + 80) without ever writing storage at match time.
    function _batchPair(QView memory a, QView memory b, uint256 idA, uint256 idB) private {
        (ebool matched, euint64 fillPrice, euint64 fillSize) = _fillPair(a, b);

        // Contract-only ACL — identical to matchQuotes: NO maker grant
        // happens until both makers open the match (consent-to-open).
        FHE.allowThis(matched);
        FHE.allowThis(fillPrice);
        FHE.allowThis(fillSize);

        uint256 matchId = _matches.length;
        _matches.push(Match({quoteA: idA, quoteB: idB, matched: matched, fillPrice: fillPrice, fillSize: fillSize}));
        emit MatchCreated(matchId, idA, idB);

        // Running remaining -= this fill. Plain FHE.sub is safe with no
        // clamp: fillSize is 0 or min(a.rem, b.rem), never above either
        // side's running remaining, so it cannot underflow.
        a.rem = FHE.sub(a.rem, fillSize);
        b.rem = FHE.sub(b.rem, fillSize);
    }

    // --- views ---

    function quoteCount() external view returns (uint256) {
        return _quotes.length;
    }

    function matchCount() external view returns (uint256) {
        return _matches.length;
    }

    /// @notice Handles only — decryption is ACL-gated per reader. The maker
    ///         holds a read grant on their own remaining size.
    function getQuote(uint256 quoteId)
        external
        view
        returns (address maker, uint64 expiry, bool active, ebool side, euint64 price, euint64 remaining)
    {
        Quote storage q = _quotes[quoteId];
        return (q.maker, q.expiry, q.active, q.side, q.price, q.remaining);
    }

    /// @notice v8 targeted RFQ: who may match this quote (zero = anyone).
    function quoteCounterparty(uint256 quoteId) external view returns (address) {
        return _quotes[quoteId].counterparty;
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
