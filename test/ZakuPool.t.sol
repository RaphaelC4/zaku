// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Phase 1 gate: encrypted quotes → FHE overlap → selective fill
///         decryption (two counterparties only).
contract ZakuPoolTest is TestFhevm {
    ZakuPool internal pool;

    address internal alice;
    uint256 internal alicePk;
    address internal bob;
    uint256 internal bobPk;
    address internal charlie;
    uint256 internal charliePk;

    function setUp() public override {
        super.setUp();
        (alice, alicePk) = makeAddrAndKey("alice");
        (bob, bobPk) = makeAddrAndKey("bob");
        (charlie, charliePk) = makeAddrAndKey("charlie");
        pool = new ZakuPool();
    }

    // --- helpers ------------------------------------------------------------

    function _submit(address maker, bool side, uint64 price, uint64 size, uint64 ttl) internal returns (uint256 id) {
        // one input proof covers side + price + size, as the Zama SDK produces
        EncryptedInput memory input = encryptValues(tvBool(side), tvUint64(price), tvUint64(size), address(pool), maker);
        vm.prank(maker);
        id = pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp + ttl)
        );
    }

    /// @dev External wrappers so negative tests can use a low-level call:
    ///      any revert anywhere in the frame surfaces as ok=false, instead
    ///      of vm.expectRevert attaching to the wrong external call inside
    ///      the decrypt pipeline (permit signing, KMS round-trip, ...).
    function extDecryptEbool(bytes32 handle, uint256 pk) external returns (bool) {
        return decrypt(ebool.wrap(handle), address(pool), pk);
    }

    function extDecryptUint64(bytes32 handle, uint256 pk) external returns (uint64) {
        return decrypt(euint64.wrap(handle), address(pool), pk);
    }

    function extDecryptPublicUint64(bytes32 handle) external returns (uint64) {
        return decryptPublic(euint64.wrap(handle));
    }

    // --- positive: overlap matches ------------------------------------------

    function test_overlappingBuySell_matchAtMidpoint() public {
        // alice buys at up to 100, size 10; bob sells at 90, size 6 → overlap
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        // permissionless matcher (charlie, not a party)
        vm.prank(charlie);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);

        // both counterparties see the same fill: midpoint (100+90)/2 = 95,
        // size = min(10,6) = 6
        assertTrue(decrypt(matched, address(pool), alicePk), "alice should see match");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 95, "alice fill price");
        assertEq(decrypt(fillSize, address(pool), alicePk), 6, "alice fill size");

        assertTrue(decrypt(matched, address(pool), bobPk), "bob should see match");
        assertEq(decrypt(fillPrice, address(pool), bobPk), 95, "bob fill price");
        assertEq(decrypt(fillSize, address(pool), bobPk), 6, "bob fill size");

        // both quotes consumed
        (,, bool activeA,,,) = pool.getQuote(buyId);
        (,, bool activeB,,,) = pool.getQuote(sellId);
        assertFalse(activeA, "buy quote consumed");
        assertFalse(activeB, "sell quote consumed");
    }

    // --- negative: no overlap -----------------------------------------------

    function test_nonOverlapping_noMatch() public {
        // buy at 80 < sell at 90 → no overlap, fill must decrypt to zero
        uint256 buyId = _submit(alice, true, 80, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 5, 1 hours);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "no overlap");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
        assertEq(decrypt(fillSize, address(pool), alicePk), 0, "fill size zeroed");
    }

    function test_sameSide_noMatch() public {
        // both BUY → sides never differ, even though prices would "overlap"
        uint256 idA = _submit(alice, true, 100, 10, 1 hours);
        uint256 idB = _submit(bob, true, 120, 10, 1 hours);
        pool.matchQuotes(idA, idB);

        (,, ebool matched, euint64 fillPrice,) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "same side");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
    }

    // --- negative: access control -------------------------------------------

    function test_thirdPartyCannotDecryptFill() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);

        // charlie is not a party: decryption must fail for him
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), charliePk));
        assertFalse(ok, "charlie must not decrypt the verdict");

        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillPrice), charliePk));
        assertFalse(ok, "charlie must not decrypt fill price");

        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillSize), charliePk));
        assertFalse(ok, "charlie must not decrypt fill size");
    }

    function test_fillNotPubliclyDecryptable() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);

        // the fill must never be publicly decryptable (no makePubliclyDecryptable)
        (bool ok,) =
            address(this).call(abi.encodeWithSignature("extDecryptPublicUint64(bytes32)", euint64.unwrap(fillPrice)));
        assertFalse(ok, "fill price must not be publicly decryptable");

        (ok,) = address(this).call(abi.encodeWithSignature("extDecryptPublicUint64(bytes32)", euint64.unwrap(fillSize)));
        assertFalse(ok, "fill size must not be publicly decryptable");

        // matched verdict is ebool — reuse the uint64 wrapper's sibling
        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), charliePk));
        assertFalse(ok, "verdict must not be publicly visible to third party");
    }

    // --- lifecycle: cancel / self / expiry ----------------------------------

    function test_cancelledQuoteCannotMatch() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        vm.prank(alice);
        pool.cancelQuote(buyId);

        vm.expectRevert(ZakuPool.Inactive.selector);
        pool.matchQuotes(buyId, sellId);
    }

    function test_selfMatchReverts() public {
        _submit(alice, true, 100, 10, 1 hours);
        _submit(alice, false, 90, 6, 1 hours);

        vm.expectRevert(ZakuPool.SelfMatch.selector);
        pool.matchQuotes(0, 1);
    }

    function test_expiredQuoteCannotMatch() public {
        uint256 buyId = _submit(alice, true, 100, 10, 100);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        vm.warp(block.timestamp + 101);

        vm.expectRevert(ZakuPool.Expired.selector);
        pool.matchQuotes(buyId, sellId);
    }

    function test_submitWithPastExpiryReverts() public {
        EncryptedInput memory input = encryptValues(tvBool(true), tvUint64(100), tvUint64(10), address(pool), alice);

        vm.prank(alice);
        vm.expectRevert(ZakuPool.InvalidQuote.selector);
        pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp)
        );
    }

    function test_cancelByNonMakerReverts() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);

        vm.prank(charlie);
        vm.expectRevert(ZakuPool.NotMaker.selector);
        pool.cancelQuote(buyId);
    }
}
