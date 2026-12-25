// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Phase 1 gate: encrypted quotes → FHE overlap → consent-to-open
///         reveal → selective fill decryption (two counterparties only).
///
///         v2: matchQuotes reveals NOTHING and burns NOTHING. The verdict
///         and fill decrypt only after BOTH makers call reveal() — the
///         anti-pinging control (see docs/THREAT-MODEL.md §4.3/§8).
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
        pool = new ZakuPool(address(this), address(0x1), 3600);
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

    /// @dev Consent-to-open: both makers call reveal(). Only after the
    ///      second call are the verdict and fill allowed to the pair.
    function _open(uint256 matchId) internal {
        (uint256 quoteA, uint256 quoteB,,,) = pool.getMatch(matchId);
        (address makerA,,,,,) = pool.getQuote(quoteA);
        (address makerB,,,,,) = pool.getQuote(quoteB);
        vm.prank(makerA);
        pool.reveal(matchId);
        vm.prank(makerB);
        pool.reveal(matchId);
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

    // --- positive: overlap matches after consent ----------------------------

    function test_overlappingBuySell_matchAtMidpoint() public {
        // alice buys at up to 100, size 10; bob sells at 90, size 6 → overlap
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        // permissionless matcher (charlie, not a party)
        vm.prank(charlie);
        pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);

        // consent-to-open: before both makers reveal, even the MAKERS
        // cannot decrypt — a forced match extracts nothing
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), alicePk));
        assertFalse(ok, "sealed until both reveal");

        _open(0);

        // both counterparties see the same fill: midpoint (100+90)/2 = 95,
        // size = min(10,6) = 6. Re-read after open: v6 rotates the
        // matched/fillSize handles at the second reveal (the cross-match
        // cap replaces them before the grants), so the pre-open handles
        // stay sealed forever — which the check above also proves.
        (,, matched, fillPrice, fillSize) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), alicePk), "alice should see match");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 95, "alice fill price");
        assertEq(decrypt(fillSize, address(pool), alicePk), 6, "alice fill size");

        assertTrue(decrypt(matched, address(pool), bobPk), "bob should see match");
        assertEq(decrypt(fillPrice, address(pool), bobPk), 95, "bob fill price");
        assertEq(decrypt(fillSize, address(pool), bobPk), 6, "bob fill size");

        // no burn: matching never flips active — only the maker's cancel does
        (,, bool activeA,,,) = pool.getQuote(buyId);
        (,, bool activeB,,,) = pool.getQuote(sellId);
        assertTrue(activeA, "buy quote still active");
        assertTrue(activeB, "sell quote still active");

        // opening consumed the fill from each encrypted remaining size:
        // alice 10-6=4, bob 6-6=0
        (,,,,, euint64 remA) = pool.getQuote(buyId);
        (,,,,, euint64 remB) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 4, "alice remaining after fill");
        assertEq(decrypt(remB, address(pool), bobPk), 0, "bob remaining after fill");
    }

    // --- negative: no overlap -----------------------------------------------

    function test_nonOverlapping_noMatch() public {
        // buy at 80 < sell at 90 → no overlap, fill must decrypt to zero
        uint256 buyId = _submit(alice, true, 80, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 5, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "no overlap");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
        assertEq(decrypt(fillSize, address(pool), alicePk), 0, "fill size zeroed");

        // a failed match consumes nothing: both quotes survive intact
        (,, bool activeA,,,) = pool.getQuote(buyId);
        (,, bool activeB,,,) = pool.getQuote(sellId);
        assertTrue(activeA, "buy survives failed match");
        assertTrue(activeB, "sell survives failed match");
        (,,,,, euint64 remA) = pool.getQuote(buyId);
        assertEq(decrypt(remA, address(pool), alicePk), 10, "remaining untouched");
    }

    function test_sameSide_noMatch() public {
        // both BUY → sides never differ, even though prices would "overlap"
        uint256 idA = _submit(alice, true, 100, 10, 1 hours);
        uint256 idB = _submit(bob, true, 120, 10, 1 hours);
        pool.matchQuotes(idA, idB);
        _open(0);

        (,, ebool matched, euint64 fillPrice,) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "same side");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
    }

    // --- negative: access control -------------------------------------------

    function test_thirdPartyCannotDecryptFill() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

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
        _open(0);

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

    // --- consent-to-open: the anti-pinging control --------------------------

    function test_forcedMatch_revealsNothingUntilBothOpen() public {
        // the review's attack shape: anyone pairs a victim's quote with
        // theirs — nothing may decrypt, and no public state may change
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        vm.prank(charlie);
        uint256 matchId = pool.matchQuotes(buyId, sellId);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(matchId);

        // not even the makers can decrypt before both reveal
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), alicePk));
        assertFalse(ok, "victim sealed before consent");

        // and the attacker (charlie, the matcher) learns nothing either
        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillPrice), charliePk));
        assertFalse(ok, "attacker learns no price");

        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillSize), charliePk));
        assertFalse(ok, "attacker learns no size");

        // no public state changed: neither quote burned, nobody consented
        (,, bool activeA,,,) = pool.getQuote(buyId);
        (,, bool activeB,,,) = pool.getQuote(sellId);
        assertTrue(activeA, "no burn: buy still active");
        assertTrue(activeB, "no burn: sell still active");
        assertFalse(pool.revealed(matchId, alice), "victim never consented");
        assertFalse(pool.revealed(matchId, bob), "counterparty never consented");
    }

    function test_revealRequiresBothMakers() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        // alice alone: records intent (public), verdict stays sealed
        vm.prank(alice);
        pool.reveal(0);
        assertTrue(pool.revealed(0, alice), "alice's request recorded");
        assertFalse(pool.revealed(0, bob), "bob has not consented");

        (,, ebool matched,,) = pool.getMatch(0);
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), alicePk));
        assertFalse(ok, "still sealed after one-sided reveal");

        // second maker completes the open → now the pair can decrypt
        // (re-read: v6 rotates matched at the second reveal — the
        // cross-match cap replaces the handle before the grants)
        vm.prank(bob);
        pool.reveal(0);
        (,, matched,,) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), alicePk), "open after both");
        assertTrue(decrypt(matched, address(pool), bobPk), "open for bob too");
    }

    function test_doubleRevealReverts() public {
        _submit(alice, true, 100, 10, 1 hours);
        _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(0, 1);

        vm.prank(alice);
        pool.reveal(0);

        vm.prank(alice);
        vm.expectRevert(ZakuPool.AlreadyRevealed.selector);
        pool.reveal(0);
    }

    function test_nonMakerRevealReverts() public {
        _submit(alice, true, 100, 10, 1 hours);
        _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(0, 1);

        vm.prank(charlie);
        vm.expectRevert(ZakuPool.NotMaker.selector);
        pool.reveal(0);
    }

    function test_revealRevertsAfterQuoteCancelled() public {
        // v7: one maker opens, then cancels their quote — the consent dies
        // with the quote, so the second maker can never complete the reveal.
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        vm.prank(alice);
        pool.reveal(0);
        vm.prank(alice);
        pool.cancelQuote(buyId);

        vm.prank(bob);
        vm.expectRevert(ZakuPool.Inactive.selector);
        pool.reveal(0);
        assertFalse(pool.revealed(0, bob), "bob's reveal not recorded");
    }

    function test_revealRevertsAfterQuoteExpiry() public {
        // v7: a first reveal cannot sit pending until the price suits the
        // first opener — after either quote expires, the second reveal
        // reverts and nothing decrypts.
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        vm.prank(alice);
        pool.reveal(0);

        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(bob);
        vm.expectRevert(ZakuPool.Expired.selector);
        pool.reveal(0);
        assertFalse(pool.revealed(0, bob), "bob's reveal not recorded");
    }

    // --- remaining size: consumption / partial fills / inert consumed -------

    function test_consumedQuoteCannotMatchAgain() public {
        // bob's quote is fully consumed (remaining 0) after the first open —
        // a second match on the same pair decrypts to no-match even though
        // the quote is still active (matching never burns, consumption gates)
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        vm.warp(block.timestamp + pool.MATCH_COOLDOWN()); // per-caller match cooldown
        pool.matchQuotes(buyId, sellId);
        _open(1);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(1);
        assertFalse(decrypt(matched, address(pool), alicePk), "consumed quote cannot match");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "no fill price");
        assertEq(decrypt(fillSize, address(pool), alicePk), 0, "no fill size");
    }

    function test_partialFill_remainingDecrements() public {
        // alice buys 10, bob sells 6 → alice keeps 4, bob is done
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        (,,,,, euint64 remA) = pool.getQuote(buyId);
        assertEq(decrypt(remA, address(pool), alicePk), 4, "alice keeps 4 after first fill");

        // charlie sells 5 against alice's leftover 4 → fill = min(4,5) = 4
        uint256 sell2 = _submit(charlie, false, 80, 5, 1 hours);
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN()); // per-caller match cooldown
        pool.matchQuotes(buyId, sell2);
        _open(1);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(1);
        assertTrue(decrypt(matched, address(pool), alicePk), "second leg matches");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 90, "midpoint (100+80)/2");
        assertEq(decrypt(fillSize, address(pool), alicePk), 4, "min(4,5)");

        (,,,,, euint64 remA2) = pool.getQuote(buyId);
        (,,,,, euint64 remC) = pool.getQuote(sell2);
        assertEq(decrypt(remA2, address(pool), alicePk), 0, "alice fully filled");
        assertEq(decrypt(remC, address(pool), charliePk), 1, "charlie keeps 1");
    }

    function test_staleMatchCappedToRemaining_neverOverClaims() public {
        // Two matches on one quote opened with NO reveal between: both
        // fills compute against the same storage remaining (10), so on
        // v5 the second match over-claimed what was actually left (fill
        // 5 vs 4 remaining — audit finding 5). v6 caps each match's
        // fill to BOTH quotes' current remaining at the second reveal,
        // so the stale match settles exactly what is left, never more.
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours); // fill 6 @ 95
        uint256 sell2 = _submit(charlie, false, 80, 5, 1 hours); // stale fill 5 @ 90
        pool.matchQuotes(buyId, sellId);
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN()); // per-caller match cooldown
        pool.matchQuotes(buyId, sell2); // both created before any reveal

        _open(0); // alice 10 -> 4 (fill 6)
        _open(1); // stale match capped to the 4 left

        // the first match fills exactly as computed (re-read after open:
        // v6 rotates matched/fillSize at the second reveal)
        (,, ebool m0,, euint64 fs0) = pool.getMatch(0);
        assertTrue(decrypt(m0, address(pool), alicePk), "first match crosses");
        assertEq(decrypt(fs0, address(pool), alicePk), 6, "first fill min(10,6)");

        // the stale match still crosses — but its fill is capped to what
        // BOTH sides can still deliver: min(5 stale, 4 alice left,
        // 5 charlie left) = 4. No over-claim is possible anymore.
        (,, ebool m1,, euint64 fs1) = pool.getMatch(1);
        assertTrue(decrypt(m1, address(pool), alicePk), "stale match still crosses");
        assertEq(decrypt(fs1, address(pool), alicePk), 4, "capped to what is left - no over-claim");

        // consumption matches the cap exactly: alice fully consumed,
        // charlie's 5-size quote keeps 1 for a real counterparty
        (,,,,, euint64 remA) = pool.getQuote(buyId);
        assertEq(decrypt(remA, address(pool), alicePk), 0, "alice fully consumed, never below zero");
        (,,,,, euint64 remC) = pool.getQuote(sell2);
        assertEq(decrypt(remC, address(pool), charliePk), 1, "charlie keeps the unmatched 1");
    }

    function test_failedMatch_quotesSurviveForRealCounterparty() public {
        // non-crossing pair burns nothing — both quotes stay matchable
        uint256 buyId = _submit(alice, true, 80, 10, 1 hours); // buy ≤ 80
        uint256 sellId = _submit(bob, false, 90, 5, 1 hours); // sell ≥ 90 → no cross
        pool.matchQuotes(buyId, sellId);
        _open(0);
        (,, ebool m0,,) = pool.getMatch(0);
        assertFalse(decrypt(m0, address(pool), alicePk), "no cross");

        // a real counterparty crosses alice's surviving quote
        uint256 sell2 = _submit(bob, false, 70, 3, 1 hours);
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN()); // per-caller match cooldown
        pool.matchQuotes(buyId, sell2);
        _open(1);

        (,, ebool m1, euint64 fp1, euint64 fs1) = pool.getMatch(1);
        assertTrue(decrypt(m1, address(pool), alicePk), "quote survived the failed match");
        assertEq(decrypt(fp1, address(pool), alicePk), 75, "midpoint (80+70)/2");
        assertEq(decrypt(fs1, address(pool), alicePk), 3, "min(10,3)");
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

    // --- settlement attestation (off-chain NGN leg) -------------------------
    //
    //      Both makers of an OPEN match may attest that the off-chain
    //      payment settled; mutual attestation fires SettlementCompleted.
    //      Attests, never enforces on its own — v5 uses it to GATE the
    //      escrow (release needs both, refund blocked by a claim),
    //      tested in ZakuEscrow.t.sol (THREAT-MODEL §5.3 / §6).

    function test_settlementAttestation_bothPartiesComplete() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        // alice attests first — incomplete until bob does too
        vm.prank(alice);
        pool.confirmSettlement(0);
        assertTrue(pool.settlementConfirmed(0, alice), "alice's attestation recorded");
        assertFalse(pool.settlementConfirmed(0, bob), "bob has not attested");
        assertFalse(pool.settlementComplete(0), "one attestation is not settlement");

        vm.prank(bob);
        pool.confirmSettlement(0);
        assertTrue(pool.settlementConfirmed(0, bob), "bob's attestation recorded");
        assertTrue(pool.settlementComplete(0), "mutual settlement recorded on-chain");
    }

    function test_settlementConfirm_requiresOpenMatch() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);

        // sealed: nobody may attest to a fill the party cannot see yet
        vm.prank(alice);
        vm.expectRevert(ZakuPool.NotOpened.selector);
        pool.confirmSettlement(0);

        // one-sided reveal is still not open
        vm.prank(alice);
        pool.reveal(0);
        vm.prank(alice);
        vm.expectRevert(ZakuPool.NotOpened.selector);
        pool.confirmSettlement(0);
    }

    function test_settlementConfirm_notMakerReverts() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        vm.prank(charlie);
        vm.expectRevert(ZakuPool.NotMaker.selector);
        pool.confirmSettlement(0);
    }

    function test_settlementConfirm_twiceReverts() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        vm.prank(alice);
        pool.confirmSettlement(0);
        vm.prank(alice);
        vm.expectRevert(ZakuPool.AlreadyConfirmed.selector);
        pool.confirmSettlement(0);
    }

    // --- match-attempt rate limit (tape-spam control, §5.2e) ---------------

    function test_matchRateLimited_perCallerCooldown() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        pool.matchQuotes(buyId, sellId); // first attempt: allowed, records the tick
        assertEq(pool.matchCount(), 1, "first match recorded");

        // same caller inside the cooldown: bounded, nothing recorded
        vm.expectRevert(ZakuPool.MatchRateLimited.selector);
        pool.matchQuotes(buyId, sellId);
        assertEq(pool.matchCount(), 1, "rate-limited attempt records nothing");

        // the cooldown is PER CALLER — another address matches immediately
        vm.prank(charlie);
        pool.matchQuotes(buyId, sellId);
        assertEq(pool.matchCount(), 2, "other callers unaffected");

        // after the cooldown the first caller may match again
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN());
        pool.matchQuotes(buyId, sellId);
        assertEq(pool.matchCount(), 3, "cooldown elapsed, matching resumes");
    }

    // --- fuzz: fill math & saturating consumption --------------------------
    //
    //      _consumeRemaining clamps the fill BEFORE subtracting (FHE.sub is
    //      modular), so encrypted remaining hits the floor and never
    //      underflows. These fuzz the public path and assert the observable
    //      invariants: fill = min(size), each remaining drops by exactly the
    //      fill, and a batch never over-fills a maker across pairs. Sizes are
    //      bound to 1..10_000 — the math is size-independent, the bound
    //      keeps runs fast and the counterexamples readable.

    /// Bilateral: fill = min(buy, sell); both makers' remaining conserves
    /// exactly (the saturating path runs whenever one side is larger).
    function test_fuzz_bilateralFillIsMinAndRemainingConserves(uint64 buySize, uint64 sellSize) public {
        uint64 b = uint64(bound(buySize, 1, 10_000));
        uint64 s = uint64(bound(sellSize, 1, 10_000));

        uint256 buyId = _submit(alice, true, 100, b, 1 hours);
        uint256 sellId = _submit(bob, false, 90, s, 1 hours);
        pool.matchQuotes(buyId, sellId);
        _open(0);

        (,, ebool matched,, euint64 fillSize) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), alicePk), "crossing prices always match");

        uint64 fill = decrypt(fillSize, address(pool), alicePk);
        assertEq(fill, b < s ? b : s, "fill = min(buy, sell) - no overfill either side");

        (,,,,, euint64 remBuy) = pool.getQuote(buyId);
        (,,,,, euint64 remSell) = pool.getQuote(sellId);
        assertEq(decrypt(remBuy, address(pool), alicePk), b - fill, "buyer remaining = size - fill");
        assertEq(decrypt(remSell, address(pool), bobPk), s - fill, "seller remaining = size - fill");
    }

    /// Batch: the second pair fills against the RUNNING remaining (100 →
    /// 60 + 40 shape for any sizes); total fill = min(buy, sellers) —
    /// nothing lost, nothing over-claimed; buyer's storage remaining after
    /// both opens is exactly what was not filled.
    function test_fuzz_batchRunningRemainingConservesAcrossPairs(uint64 buySize, uint64 s1, uint64 s2) public {
        uint64 b = uint64(bound(buySize, 1, 10_000));
        uint64 x = uint64(bound(s1, 1, 10_000));
        uint64 y = uint64(bound(s2, 1, 10_000));

        uint256 buyId = _submit(alice, true, 100, b, 1 hours);
        {
            uint256 sell1 = _submit(bob, false, 90, x, 1 hours);
            uint256 sell2 = _submit(charlie, false, 90, y, 1 hours);
            uint256[] memory ids = new uint256[](3);
            ids[0] = buyId;
            ids[1] = sell1;
            ids[2] = sell2;
            pool.batchCross(ids); // pair order: (buy,s1) -> match 0, (buy,s2) -> match 1,
            // (s1,s2) same side -> zeroed match 2 (left sealed, irrelevant here)
        }
        _open(0);
        _open(1);

        uint64 fill0;
        uint64 fill1;
        {
            (,, ebool m0,, euint64 f0) = pool.getMatch(0);
            (,, ebool m1,, euint64 f1) = pool.getMatch(1);
            assertTrue(decrypt(m0, address(pool), alicePk), "first pair crosses");
            fill0 = decrypt(f0, address(pool), alicePk);
            fill1 = decrypt(f1, address(pool), alicePk);
            // pair 2's verdict truthfully follows the running remaining:
            // zeroed exactly when seller1 exhausted the buyer (y >= 1 always)
            assertEq(decrypt(m1, address(pool), alicePk), x < b, "verdict = buyer still has size");
        }

        uint64 exp0 = b < x ? b : x;
        assertEq(fill0, exp0, "first pair fills min(buy, seller1)");
        assertEq(fill1, b - exp0 < y ? b - exp0 : y, "second pair fills against the RUNNING remaining");
        assertLe(uint256(fill0) + uint256(fill1), uint256(b), "buyer never overfilled across pairs");
        uint64 sellersTotal = x + y;
        assertEq(fill0 + fill1, b < sellersTotal ? b : sellersTotal, "total = min(buy, sum of sellers)");

        (,,,,, euint64 remBuy) = pool.getQuote(buyId);
        assertEq(
            decrypt(remBuy, address(pool), alicePk), b - fill0 - fill1, "buyer remaining conserves after both opens"
        );
    }

    /// Saturation: first seller covers the ENTIRE buy size → the running
    /// remaining hits zero and the second pair must fill 0 with matched=false.
    /// A non-clamping sub would underflow and revert this test — passing IS
    /// the no-underflow proof, at the exact boundary the clamp protects.
    function test_fuzz_batchSaturation_exhaustedBuyerZeroesNeverUnderflows(uint64 buySize, uint64 s1, uint64 s2)
        public
    {
        uint64 b = uint64(bound(buySize, 1, 10_000));
        uint64 x = uint64(bound(s1, b, 10_000)); // seller1 covers the whole buy size
        uint64 y = uint64(bound(s2, 1, 10_000));

        uint256 buyId = _submit(alice, true, 100, b, 1 hours);
        {
            uint256 sell1 = _submit(bob, false, 90, x, 1 hours);
            uint256 sell2 = _submit(charlie, false, 90, y, 1 hours);
            uint256[] memory ids = new uint256[](3);
            ids[0] = buyId;
            ids[1] = sell1;
            ids[2] = sell2;
            pool.batchCross(ids);
        }
        _open(0);
        _open(1);

        {
            (,, ebool m0,, euint64 f0) = pool.getMatch(0);
            (,, ebool m1,, euint64 f1) = pool.getMatch(1);
            assertTrue(decrypt(m0, address(pool), alicePk), "seller1 crosses the full buy size");
            assertEq(decrypt(f0, address(pool), alicePk), b, "seller1 absorbs the entire buy size");

            assertFalse(decrypt(m1, address(pool), alicePk), "exhausted buyer cannot cross the second pair");
            assertEq(decrypt(f1, address(pool), alicePk), 0, "saturating: second fill is exactly zero");
        }

        (,,,,, euint64 remBuy) = pool.getQuote(buyId);
        assertEq(decrypt(remBuy, address(pool), alicePk), 0, "buyer remaining floored at zero, never underflowed");
    }
}
