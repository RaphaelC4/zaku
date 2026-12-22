// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {StdFhevmChains} from "@fhevm/forge/StdFhevmChains.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Phase 2 gate: the complete Zaku flow against the LIVE BSC testnet
///         FHEVM stack (fork) — two sealed quotes, match on ciphertext,
///         consent-to-open reveal, selective fill decryption to the pair,
///         denial to everyone else.
///
///         This is the pre-deployment E2E: it proves the single input proof
///         covers all three encrypted inputs through the real input verifier,
///         and that the ACL grants behave on the real ACL contract.
contract ZakuPoolForkTest is TestFhevm {
    ZakuPool internal pool;
    address internal alice;
    uint256 internal alicePk;
    address internal bob;
    uint256 internal bobPk;
    address internal charlie;
    uint256 internal charliePk;

    function _setupForkAndActors() internal {
        StdFhevmChains.FhevmChain memory chain = getFhevmChain("testnet", "bnb_smart_chain_testnet");
        fhevm.createSelectFork(chain);
        pool = new ZakuPool(address(this), address(0x1), 3600);
        (alice, alicePk) = makeAddrAndKey("alice");
        (bob, bobPk) = makeAddrAndKey("bob");
        (charlie, charliePk) = makeAddrAndKey("charlie");
    }

    function _submit(address maker, bool side, uint64 price, uint64 size, uint64 ttl) internal returns (uint256 id) {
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

    // external wrappers for the negative assertions (any revert in the frame
    // surfaces as ok=false — see ZakuPool.t.sol for why)
    function extDecryptEbool(bytes32 handle, uint256 pk) external returns (bool) {
        return decrypt(ebool.wrap(handle), address(pool), pk);
    }

    function extDecryptUint64(bytes32 handle, uint256 pk) external returns (uint64) {
        return decrypt(euint64.wrap(handle), address(pool), pk);
    }

    /// @dev Consent-to-open: both makers call reveal() — only then are the
    ///      verdict and fill allowed to the pair (live-stack ACL check).
    function _open(uint256 matchId) internal {
        (uint256 quoteA, uint256 quoteB,,,) = pool.getMatch(matchId);
        (address makerA,,,,,) = pool.getQuote(quoteA);
        (address makerB,,,,,) = pool.getQuote(quoteB);
        vm.prank(makerA);
        pool.reveal(matchId);
        vm.prank(makerB);
        pool.reveal(matchId);
    }

    function test_fullFlowOnLiveBscTestnetStack() public {
        _setupForkAndActors();

        // two sealed quotes: alice buys up to 100, bob sells at 90 → overlap
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        // permissionless match (charlie pokes it) — reveals nothing
        vm.prank(charlie);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);

        // consent-to-open on the LIVE stack: even alice cannot decrypt
        // before both makers reveal (anti-pinging, real ACL contract)
        (bool okPre,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), alicePk));
        assertFalse(okPre, "sealed until both reveal (live stack)");

        _open(0);

        // Re-read after open: v6 rotates the matched/fillSize handles at
        // the second reveal (the cross-match cap replaces them before the
        // grants), so the pre-open handles checked above stay sealed
        // forever. fillPrice is not rotated, but re-read all three.
        (,, matched, fillPrice, fillSize) = pool.getMatch(0);

        // both counterparties decrypt the same fill: midpoint 95, size 6
        assertTrue(decrypt(matched, address(pool), alicePk), "alice should see match");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 95, "alice fill price");
        assertEq(decrypt(fillSize, address(pool), alicePk), 6, "alice fill size");

        assertTrue(decrypt(matched, address(pool), bobPk), "bob should see match");
        assertEq(decrypt(fillPrice, address(pool), bobPk), 95, "bob fill price");
        assertEq(decrypt(fillSize, address(pool), bobPk), 6, "bob fill size");

        // third party: no verdict, no price, no size
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), charliePk));
        assertFalse(ok, "charlie must not decrypt the verdict");

        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillPrice), charliePk));
        assertFalse(ok, "charlie must not decrypt fill price");
    }

    function test_noCrossingQuotesOnLiveStack() public {
        _setupForkAndActors();

        // buy at 80 < sell at 90 → no overlap; fill must decrypt to zero for
        // the pair after both open it (the verdict itself is still false)
        uint256 buyId = _submit(alice, true, 80, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 5, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "no overlap");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
        assertEq(decrypt(fillSize, address(pool), alicePk), 0, "fill size zeroed");
    }
}
