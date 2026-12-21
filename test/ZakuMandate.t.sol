// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice §7 gate: the signed-mandate (agent) path. FHE hides the terms,
///         the EIP-712 signature binds them — an agent can only relay what
///         the maker signed, byte-for-byte.
///
///         Flow under test: maker encrypts (bound to the agent's address,
///         since the input proof verifies against msg.sender), maker signs
///         QuoteMandate(maker, side, price, size, expiry), agent submits.
contract ZakuMandateTest is TestFhevm {
    ZakuPool internal pool;

    address internal maker;
    uint256 internal makerPk;
    address internal agent;
    uint256 internal agentPk;
    address internal bob;
    uint256 internal bobPk;
    address internal mallory;
    uint256 internal malloryPk;

    function setUp() public override {
        super.setUp();
        (maker, makerPk) = makeAddrAndKey("maker");
        (agent, agentPk) = makeAddrAndKey("agent");
        (bob, bobPk) = makeAddrAndKey("bob");
        (mallory, malloryPk) = makeAddrAndKey("mallory");
        pool = new ZakuPool(address(this), address(0x1), 3600);
    }

    // --- helpers ------------------------------------------------------------

    /// @dev The maker encrypts their own plaintext terms, but binds the
    ///      proof to the AGENT's address — only that agent can relay it
    ///      (Impl.verify checks the proof against msg.sender).
    function _encryptForAgent(bool side, uint64 price, uint64 size) internal returns (EncryptedInput memory) {
        return encryptValues(tvBool(side), tvUint64(price), tvUint64(size), address(pool), agent);
    }

    function _signMandate(bytes32 sideH, bytes32 priceH, bytes32 sizeH, uint64 expiry, uint256 pk)
        internal
        view
        returns (bytes memory)
    {
        bytes32 structHash = keccak256(abi.encode(pool.MANDATE_TYPEHASH(), maker, sideH, priceH, sizeH, expiry));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", pool.domainSeparator(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        return abi.encodePacked(r, s, v);
    }

    function _submitViaAgent(EncryptedInput memory input, uint64 expiry, bytes memory mandate)
        internal
        returns (uint256 id)
    {
        vm.prank(agent);
        id = pool.submitQuoteFor(
            maker,
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            expiry,
            mandate
        );
    }

    // --- positive -----------------------------------------------------------

    function test_agentSubmitsWithValidMandate() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(input.externalEboolAt(0)),
            externalEuint64.unwrap(input.externalEuint64At(1)),
            externalEuint64.unwrap(input.externalEuint64At(2)),
            expiry,
            makerPk
        );

        uint256 id = _submitViaAgent(input, expiry, mandate);

        // The quote belongs to the MAKER, not the agent.
        (address qMaker, uint64 qExpiry, bool active,,,) = pool.getQuote(id);
        assertEq(qMaker, maker, "quote maker is the signer");
        assertEq(qExpiry, expiry, "expiry matches the mandate");
        assertTrue(active, "quote active");
    }

    function test_mandateQuoteMatchesNormally_andFillStaysWithPair() public {
        // maker's agent-submitted BUY…
        EncryptedInput memory buy = _encryptForAgent(true, 100, 6);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(buy.externalEboolAt(0)),
            externalEuint64.unwrap(buy.externalEuint64At(1)),
            externalEuint64.unwrap(buy.externalEuint64At(2)),
            expiry,
            makerPk
        );
        uint256 buyId = _submitViaAgent(buy, expiry, mandate);

        // …crosses bob's ordinary SELL.
        EncryptedInput memory sell = encryptValues(tvBool(false), tvUint64(90), tvUint64(6), address(pool), bob);
        vm.prank(bob);
        uint256 sellId = pool.submitQuote(
            sell.externalEboolAt(0),
            sell.externalEuint64At(1),
            sell.externalEuint64At(2),
            sell.inputProof(),
            uint64(block.timestamp + 1 hours)
        );

        // permissionless match — reveals nothing on its own
        pool.matchQuotes(buyId, sellId);

        // consent-to-open: both makers must reveal before anything decrypts
        vm.prank(maker);
        pool.reveal(0);
        vm.prank(bob);
        pool.reveal(0);

        // fill decrypts to the maker (the pair), never to the agent or others
        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), makerPk), "maker sees the verdict");
        assertEq(decrypt(fillPrice, address(pool), makerPk), 95, "midpoint of 100/90");
        assertEq(decrypt(fillSize, address(pool), makerPk), 6, "min size");
        // the agent is NOT the maker — no ACL on the fill
        vm.expectRevert();
        this.extDecryptUint64(euint64.unwrap(fillSize), agentPk);
    }

    // --- negative: any byte outside the signature voids it ------------------

    function test_tamperedExpiryReverts() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 signedExpiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(input.externalEboolAt(0)),
            externalEuint64.unwrap(input.externalEuint64At(1)),
            externalEuint64.unwrap(input.externalEuint64At(2)),
            signedExpiry,
            makerPk
        );

        // the "1-cent change voids approval" control: expiry +1 second
        vm.prank(agent);
        vm.expectRevert(ZakuPool.InvalidSignature.selector);
        pool.submitQuoteFor(
            maker,
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            signedExpiry + 1,
            mandate
        );
    }

    function test_tamperedHandleReverts() public {
        EncryptedInput memory signedInput = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(signedInput.externalEboolAt(0)),
            externalEuint64.unwrap(signedInput.externalEuint64At(1)),
            externalEuint64.unwrap(signedInput.externalEuint64At(2)),
            expiry,
            makerPk
        );

        // agent tries to swap in a DIFFERENT encryption (price 999) while
        // replaying the maker's signature — signature is checked first
        EncryptedInput memory evil = _encryptForAgent(true, 999, 10);
        vm.prank(agent);
        vm.expectRevert(ZakuPool.InvalidSignature.selector);
        pool.submitQuoteFor(
            maker,
            evil.externalEboolAt(0),
            evil.externalEuint64At(1),
            evil.externalEuint64At(2),
            evil.inputProof(),
            expiry,
            mandate
        );
    }

    function test_wrongSignerReverts() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        // mallory signs a mandate that claims maker is the maker — but the
        // signature recovers to mallory, not maker
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(input.externalEboolAt(0)),
            externalEuint64.unwrap(input.externalEuint64At(1)),
            externalEuint64.unwrap(input.externalEuint64At(2)),
            expiry,
            malloryPk
        );

        vm.prank(agent);
        vm.expectRevert(ZakuPool.InvalidSignature.selector);
        pool.submitQuoteFor(
            maker,
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            expiry,
            mandate
        );
    }

    function test_garbageSignatureReverts() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);

        vm.prank(agent);
        vm.expectRevert(ZakuPool.InvalidSignature.selector);
        pool.submitQuoteFor(
            maker,
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            expiry,
            hex"deadbeef"
        );
    }

    function test_mandateReplayReverts() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(input.externalEboolAt(0)),
            externalEuint64.unwrap(input.externalEuint64At(1)),
            externalEuint64.unwrap(input.externalEuint64At(2)),
            expiry,
            makerPk
        );

        _submitViaAgent(input, expiry, mandate);

        // same digest again — one mandate, one quote
        vm.prank(agent);
        vm.expectRevert(ZakuPool.MandateAlreadyUsed.selector);
        pool.submitQuoteFor(
            maker,
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            expiry,
            mandate
        );
    }

    function test_agentCannotCancel() public {
        EncryptedInput memory input = _encryptForAgent(true, 100, 10);
        uint64 expiry = uint64(block.timestamp + 1 hours);
        bytes memory mandate = _signMandate(
            externalEbool.unwrap(input.externalEboolAt(0)),
            externalEuint64.unwrap(input.externalEuint64At(1)),
            externalEuint64.unwrap(input.externalEuint64At(2)),
            expiry,
            makerPk
        );
        uint256 id = _submitViaAgent(input, expiry, mandate);

        // agent authority is SUBMIT-ONLY — cancellation stays with the maker
        vm.prank(agent);
        vm.expectRevert(ZakuPool.NotMaker.selector);
        pool.cancelQuote(id);
    }

    // --- external wrapper for the negative decrypt check --------------------
    // (any revert in the decrypt pipeline surfaces as a low-level revert,
    //  same pattern as ZakuPool.t.sol)

    function extDecryptUint64(bytes32 handle, uint256 pk) external returns (uint64) {
        return decrypt(euint64.wrap(handle), address(pool), pk);
    }
}
