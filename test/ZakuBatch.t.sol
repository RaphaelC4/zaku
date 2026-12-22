// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Batch crossing gate: batchCross evaluates every distinct pair in
///         ONE transaction against a running remaining held in memory —
///         allocation across counterparties (100 -> 60 + 40, never
///         80 + 80) — while consent-to-open, the "forced match learns
///         nothing" rule and all public-state guards stay exactly as in
///         the bilateral path (see docs/THREAT-MODEL.md §5.3).
contract ZakuBatchTest is TestFhevm {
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

    // --- helpers (same conventions as ZakuPool.t.sol) ----------------------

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

    /// @dev Consent-to-open: both makers call reveal().
    function _open(uint256 matchId) internal {
        (uint256 quoteA, uint256 quoteB,,,) = pool.getMatch(matchId);
        (address makerA,,,,,) = pool.getQuote(quoteA);
        (address makerB,,,,,) = pool.getQuote(quoteB);
        vm.prank(makerA);
        pool.reveal(matchId);
        vm.prank(makerB);
        pool.reveal(matchId);
    }

    function extDecryptEbool(bytes32 handle, uint256 pk) external returns (bool) {
        return decrypt(ebool.wrap(handle), address(pool), pk);
    }

    function extDecryptUint64(bytes32 handle, uint256 pk) external returns (uint64) {
        return decrypt(euint64.wrap(handle), address(pool), pk);
    }

    function _fillSize(uint256 matchId, uint256 pk) internal returns (uint64) {
        (,,,, euint64 fillSize) = pool.getMatch(matchId);
        return decrypt(fillSize, address(pool), pk);
    }

    // --- allocation across counterparties ----------------------------------

    function test_singlePair_matchesLikeBilateral() public {
        // batch of exactly two quotes must behave like matchQuotes
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        uint256[] memory ids = new uint256[](2);
        ids[0] = buyId;
        ids[1] = sellId;
        pool.batchCross(ids);

        assertEq(pool.matchCount(), 1, "one pair in, one match out");
        _open(0);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), alicePk), "crosses");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 95, "midpoint (100+90)/2");
        assertEq(decrypt(fillSize, address(pool), alicePk), 6, "min(10,6)");

        (,,,,, euint64 remA) = pool.getQuote(buyId);
        (,,,,, euint64 remB) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 4, "alice keeps 4");
        assertEq(decrypt(remB, address(pool), bobPk), 0, "bob is done");
    }

    function test_allocatesAcrossTwoSellers() public {
        // one quote fills against TWO counterparties in one tx:
        // alice sells 100 → bob takes 60, charlie takes the other 40
        uint256 sellId = _submit(alice, false, 1600, 100, 1 hours);
        uint256 buyB = _submit(bob, true, 1610, 60, 1 hours);
        uint256 buyC = _submit(charlie, true, 1604, 40, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = buyB;
        ids[2] = buyC;
        pool.batchCross(ids);

        // pairs: alice×bob, alice×charlie, bob×charlie (both BUY → zero verdict)
        assertEq(pool.matchCount(), 3, "three pairs evaluated");

        _open(0); // alice × bob
        assertEq(_fillSize(0, alicePk), 60, "first leg takes 60");
        _open(1); // alice × charlie
        assertEq(_fillSize(1, alicePk), 40, "second leg gets the remaining 40");

        // never over-allocated: 60 + 40 = exactly the 100 that existed
        (,,,,, euint64 remA) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 0, "alice fully allocated");

        (,,,,, euint64 remB) = pool.getQuote(buyB);
        (,,,,, euint64 remC) = pool.getQuote(buyC);
        assertEq(decrypt(remB, address(pool), bobPk), 0, "bob fully filled");
        assertEq(decrypt(remC, address(pool), charliePk), 0, "charlie fully filled");
    }

    function test_neverOverfills() public {
        // two buyers each want 80 against one seller's 100:
        // 80 + 20 is the only legal allocation — never 80 + 80
        uint256 sellId = _submit(alice, false, 1600, 100, 1 hours);
        uint256 buyB = _submit(bob, true, 1610, 80, 1 hours);
        uint256 buyC = _submit(charlie, true, 1610, 80, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = buyB;
        ids[2] = buyC;
        pool.batchCross(ids);

        _open(0); // alice × bob
        _open(1); // alice × charlie

        assertEq(_fillSize(0, alicePk), 80, "first buyer fully filled");
        assertEq(_fillSize(1, alicePk), 20, "second buyer gets the remainder only");

        (,,,,, euint64 remA) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 0, "seller never exceeds 100");
    }

    function test_revealOrderIndependent() public {
        // same allocation as test_allocatesAcrossTwoSellers, but the SECOND
        // match opens first — totals must be identical either way
        uint256 sellId = _submit(alice, false, 1600, 100, 1 hours);
        uint256 buyB = _submit(bob, true, 1610, 60, 1 hours);
        uint256 buyC = _submit(charlie, true, 1604, 40, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = buyB;
        ids[2] = buyC;
        pool.batchCross(ids);

        _open(1); // alice × charlie opens FIRST
        _open(0); // alice × bob second

        assertEq(_fillSize(1, alicePk), 40, "leg opened first still fills 40");
        assertEq(_fillSize(0, alicePk), 60, "leg opened second still fills 60");

        (,,,,, euint64 remA) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 0, "total is 100 in any order");
    }

    // --- verdict rules inside a batch ---------------------------------------

    function test_nonCrossingPairZeroed() public {
        // buy at 80 < sell at 90: the pair exists but decrypts to NO FILL
        uint256 buyId = _submit(alice, true, 80, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 5, 1 hours);

        uint256[] memory ids = new uint256[](2);
        ids[0] = buyId;
        ids[1] = sellId;
        pool.batchCross(ids);
        _open(0);

        (,, ebool matched, euint64 fillPrice, euint64 fillSize) = pool.getMatch(0);
        assertFalse(decrypt(matched, address(pool), alicePk), "no overlap");
        assertEq(decrypt(fillPrice, address(pool), alicePk), 0, "fill price zeroed");
        assertEq(decrypt(fillSize, address(pool), alicePk), 0, "fill size zeroed");

        // a failed pair consumes nothing
        (,,,,, euint64 remA) = pool.getQuote(buyId);
        assertEq(decrypt(remA, address(pool), alicePk), 10, "remaining untouched");
    }

    // --- same-maker skipping ------------------------------------------------

    function test_sameMakerPairsSkipped() public {
        // alice's own BUY × SELL would cross — it must be skipped, not
        // matched (self-match guard), while the cross-maker pairs proceed
        uint256 aliceBuy = _submit(alice, true, 100, 10, 1 hours);
        uint256 aliceSell = _submit(alice, false, 90, 6, 1 hours);
        uint256 bobSell = _submit(bob, false, 90, 5, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = aliceBuy;
        ids[1] = aliceSell;
        ids[2] = bobSell;
        pool.batchCross(ids);

        // 3 pairs possible, 1 skipped → 2 matches
        assertEq(pool.matchCount(), 2, "same-maker pair skipped");

        // first match is aliceBuy × bobSell (the pair order the loop visits)
        (uint256 qA, uint256 qB,,,) = pool.getMatch(0);
        assertEq(qA, aliceBuy, "first match starts at quote 0");
        assertEq(qB, bobSell, "quote 1 (same maker) skipped");

        // forced batch changed NOTHING public: no burns, no consent flags
        (,, bool active0,,,) = pool.getQuote(aliceBuy);
        (,, bool active1,,,) = pool.getQuote(aliceSell);
        (,, bool active2,,,) = pool.getQuote(bobSell);
        assertTrue(active0, "still active");
        assertTrue(active1, "still active");
        assertTrue(active2, "still active");
        assertFalse(pool.revealed(0, alice), "no consent recorded");
        assertFalse(pool.revealed(0, bob), "no consent recorded");
    }

    function test_allSameMakerReverts() public {
        _submit(alice, true, 100, 10, 1 hours);
        _submit(alice, false, 90, 6, 1 hours);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 1;

        vm.expectRevert(ZakuPool.SelfMatch.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "no match created");
    }

    // --- public-state guards (same as bilateral) ---------------------------

    function test_expiredReverts() public {
        uint256 buyId = _submit(alice, true, 100, 10, 100);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        vm.warp(block.timestamp + 101);

        uint256[] memory ids = new uint256[](2);
        ids[0] = buyId;
        ids[1] = sellId;

        vm.expectRevert(ZakuPool.Expired.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "reverted before any pair was built");
    }

    function test_inactiveReverts() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);

        vm.prank(alice);
        pool.cancelQuote(buyId);

        uint256[] memory ids = new uint256[](2);
        ids[0] = buyId;
        ids[1] = sellId;

        vm.expectRevert(ZakuPool.Inactive.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "reverted before any pair was built");
    }

    function test_duplicateReverts() public {
        _submit(alice, true, 100, 10, 1 hours);
        _submit(bob, false, 90, 6, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = 0;
        ids[1] = 1;
        ids[2] = 0; // duplicate

        vm.expectRevert(ZakuPool.InvalidQuote.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "reverted before any pair was built");
    }

    function test_unknownIdReverts() public {
        _submit(alice, true, 100, 10, 1 hours);

        uint256[] memory ids = new uint256[](2);
        ids[0] = 0;
        ids[1] = 99; // never existed

        vm.expectRevert();
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "reverted before any pair was built");
    }

    function test_tooLargeReverts() public {
        // one quote above MAX_BATCH — rejected before any state read
        uint256 cap = pool.MAX_BATCH();
        uint256[] memory ids = new uint256[](cap + 1);
        for (uint256 i = 0; i <= cap; i++) {
            ids[i] = _submit(i % 2 == 0 ? alice : bob, i % 2 == 0, 100, 10, 1 hours);
        }

        vm.expectRevert(ZakuPool.BatchTooLarge.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "no pair built");
    }

    function test_maxBatchWorstCase() public {
        // a full-cap batch at its WORST-CASE pair count (makers round-robin
        // so only3 pairs are same-maker skips): for cap 6 that is
        // 15 pairs − 3 skips = 12 computed pairs in ONE transaction —
        // the HCU-per-tx stress case that sizes MAX_BATCH.
        uint256 cap = pool.MAX_BATCH();
        address[3] memory makers = [alice, bob, charlie];
        uint64[6] memory prices = [uint64(1600), 1610, 1600, 1610, 1590, 1610];
        uint64[6] memory sizes = [uint64(100), 60, 30, 40, 50, 20];

        uint256[] memory ids = new uint256[](cap);
        for (uint256 i = 0; i < cap; i++) {
            bool side = i % 2 == 1; // 0 SELL, 1 BUY, 2 SELL, 3 BUY, ...
            ids[i] = _submit(makers[i % 3], side, prices[i], sizes[i], 1 hours);
        }

        pool.batchCross(ids);

        // pair math: total = n(n-1)/2, skips = sum over makers of C(count,2)
        uint256 total = cap * (cap - 1) / 2;
        uint256 skips;
        for (uint256 m = 0; m < 3; m++) {
            uint256 cnt = cap / 3 + (m < cap % 3 ? 1 : 0);
            skips += cnt * (cnt - 1) / 2;
        }
        assertEq(pool.matchCount(), total - skips, "all non-same-maker pairs computed");

        // sanity: the opening leg fills normally inside the big batch
        _open(0); // alice sell × bob buy (pair 0,1)
        assertEq(_fillSize(0, alicePk), 60, "leg fills min(100,60)");
    }

    // --- consent-to-open survives batching ----------------------------------

    function test_sealedUntilBothReveal() public {
        uint256 sellId = _submit(alice, false, 1600, 100, 1 hours);
        uint256 buyB = _submit(bob, true, 1610, 60, 1 hours);
        uint256 buyC = _submit(charlie, true, 1604, 40, 1 hours);

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = buyB;
        ids[2] = buyC;
        pool.batchCross(ids);

        (,, ebool matched,, euint64 fillSize) = pool.getMatch(0);

        // before ANY consent: not even the makers can decrypt
        (bool ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptEbool(bytes32,uint256)", ebool.unwrap(matched), alicePk));
        assertFalse(ok, "sealed until both reveal");

        // one-sided reveal: still sealed
        vm.prank(alice);
        pool.reveal(0);
        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillSize), alicePk));
        assertFalse(ok, "one consent is not enough");

        // second maker completes the open → the pair sees the fill
        // (re-read: v6 rotates matched/fillSize at the second reveal —
        // the cross-match cap replaces them before the grants; the
        // pre-open handles checked above stay sealed forever)
        vm.prank(bob);
        pool.reveal(0);
        (,, matched,, fillSize) = pool.getMatch(0);
        assertTrue(decrypt(matched, address(pool), alicePk), "open after both");
        assertEq(decrypt(fillSize, address(pool), alicePk), 60, "fill visible to the pair");
        assertEq(decrypt(fillSize, address(pool), bobPk), 60, "same fill for bob");

        // charlie is not part of match 0 — no access
        (ok,) = address(this)
            .call(abi.encodeWithSignature("extDecryptUint64(bytes32,uint256)", euint64.unwrap(fillSize), charliePk));
        assertFalse(ok, "third maker stays out");
    }

    // --- batchCross shares the per-caller match cooldown -------------------

    function test_batchRateLimited_perCallerCooldown() public {
        uint256 buyId = _submit(alice, true, 100, 10, 1 hours);
        uint256 sellId = _submit(bob, false, 90, 6, 1 hours);
        uint256[] memory ids = new uint256[](2);
        ids[0] = buyId;
        ids[1] = sellId;

        pool.batchCross(ids); // first batch: allowed, records the tick
        assertEq(pool.matchCount(), 1, "first batch recorded");

        // same caller inside the cooldown: bounded
        vm.expectRevert(ZakuPool.MatchRateLimited.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 1, "rate-limited batch records nothing");

        // after the cooldown the same caller batches again
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN());
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 2, "cooldown elapsed, batching resumes");
    }
}
