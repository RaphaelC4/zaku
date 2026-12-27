// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice v8 targeted RFQ gate: a quote may name the ONE maker allowed to
///         match it (address(0) = open to anyone). Naming a counterparty is
///         what makes consent informed for that trader — a probe from any
///         other address cannot even create a match — while open quotes keep
///         matching anyone (docs/THREAT-MODEL.md §5.3).
contract ZakuTargetedTest is TestFhevm {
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

    function _submit(address maker, bool side, uint64 price, uint64 size, address counterparty)
        internal
        returns (uint256 id)
    {
        EncryptedInput memory input = encryptValues(tvBool(side), tvUint64(price), tvUint64(size), address(pool), maker);
        vm.prank(maker);
        id = pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp + 1 hours),
            counterparty
        );
    }

    function _open(uint256 matchId) internal {
        (uint256 quoteA, uint256 quoteB,,,) = pool.getMatch(matchId);
        (address makerA,,,,,) = pool.getQuote(quoteA);
        (address makerB,,,,,) = pool.getQuote(quoteB);
        vm.prank(makerA);
        pool.reveal(matchId);
        vm.prank(makerB);
        pool.reveal(matchId);
    }

    function _fill(uint256 matchId, uint256 pk) internal returns (bool matched, uint64 fillPrice, uint64 fillSize) {
        (,, ebool m, euint64 p, euint64 s) = pool.getMatch(matchId);
        matched = decrypt(m, address(pool), pk);
        fillPrice = decrypt(p, address(pool), pk);
        fillSize = decrypt(s, address(pool), pk);
    }

    // --- open quotes --------------------------------------------------------

    function test_openQuoteMatchesAnyMaker() public {
        uint256 buyId = _submit(alice, true, 100, 10, address(0));
        uint256 sellId = _submit(bob, false, 90, 6, address(0));
        assertEq(pool.quoteCounterparty(buyId), address(0), "open buy: zero counterparty");
        assertEq(pool.quoteCounterparty(sellId), address(0), "open sell: zero counterparty");

        vm.prank(charlie); // a passer-by can still pair two open quotes
        pool.matchQuotes(buyId, sellId);
        _open(0);
        (bool matched, uint64 price, uint64 size) = _fill(0, alicePk);
        assertTrue(matched, "open pair crosses");
        assertEq(price, 95, "midpoint of 100/90");
        assertEq(size, 6, "min size");
    }

    function test_v5SubmitQuoteStaysOpen() public {
        EncryptedInput memory input = encryptValues(tvBool(true), tvUint64(100), tvUint64(10), address(pool), alice);
        vm.prank(alice);
        uint256 id = pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp + 1 hours)
        );
        assertEq(pool.quoteCounterparty(id), address(0), "5-arg overload forwards to open");
    }

    // --- targeted quotes ----------------------------------------------------

    function test_targetedQuoteOnlyMatchesNamedMaker() public {
        uint256 buyId = _submit(alice, true, 100, 10, bob);
        uint256 sellId = _submit(bob, false, 90, 6, address(0));
        assertEq(pool.quoteCounterparty(buyId), bob, "named counterparty stored");

        vm.prank(charlie); // permissionless matcher: the pair check is on the quotes
        pool.matchQuotes(buyId, sellId);
        _open(0);
        (bool matched, uint64 price, uint64 size) = _fill(0, alicePk);
        assertTrue(matched, "named pair crosses");
        assertEq(price, 95, "midpoint of 100/90");
        assertEq(size, 6, "min size");
    }

    function test_targetedQuoteBlocksStranger_bothOrders() public {
        uint256 sellId = _submit(alice, false, 100, 10, bob);
        uint256 strangerBuy = _submit(charlie, true, 110, 5, address(0));

        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.matchQuotes(sellId, strangerBuy);
        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.matchQuotes(strangerBuy, sellId);
        assertEq(pool.matchCount(), 0, "no match created for a stranger");

        // the named maker still matches afterwards: a blocked probe burns nothing
        uint256 bobBuy = _submit(bob, true, 100, 6, address(0));
        pool.matchQuotes(sellId, bobBuy);
        _open(0);
        (bool matched, uint64 price, uint64 size) = _fill(0, alicePk);
        assertTrue(matched, "named pair matches");
        assertEq(price, 100, "midpoint of 100/100");
        assertEq(size, 6, "min size");
    }

    function test_oneSidedTargetBlocks() public {
        // alice names bob; charlie names alice — neither names the actual pair
        uint256 sellId = _submit(alice, false, 100, 10, bob);
        uint256 buyId = _submit(charlie, true, 110, 10, alice);
        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.matchQuotes(sellId, buyId);
    }

    function test_mutualTargetsMatch() public {
        uint256 buyId = _submit(alice, true, 100, 10, bob);
        uint256 sellId = _submit(bob, false, 90, 6, alice);
        pool.matchQuotes(buyId, sellId);
        _open(0);
        (bool matched, uint64 price,) = _fill(0, bobPk);
        assertTrue(matched, "mutual targets cross");
        assertEq(price, 95, "midpoint of 100/90");
    }

    function test_openQuoteAcceptsTargetedCounterparty() public {
        uint256 openBuy = _submit(alice, true, 100, 10, address(0));
        uint256 targetedSell = _submit(bob, false, 90, 6, alice);

        // charlie cannot take bob's targeted sell even though alice's buy is open
        uint256 charlieBuy = _submit(charlie, true, 110, 10, address(0));
        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.matchQuotes(charlieBuy, targetedSell);

        // alice is the named maker, so this one-sided target is allowed
        pool.matchQuotes(targetedSell, openBuy);
        _open(0);
        (bool matched, uint64 price,) = _fill(0, alicePk);
        assertTrue(matched, "targeted sell x named buyer's open buy");
        assertEq(price, 95, "midpoint of 100/90");
    }

    function test_selfCounterpartyReverts() public {
        EncryptedInput memory input = encryptValues(tvBool(true), tvUint64(100), tvUint64(10), address(pool), alice);
        vm.prank(alice);
        vm.expectRevert(ZakuPool.InvalidCounterparty.selector);
        pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp + 1 hours),
            alice
        );
        assertEq(pool.quoteCount(), 0, "nothing stored");
    }

    // --- batch path ---------------------------------------------------------

    function test_batchSkipsBlockedPairs() public {
        // alice sells 10 and names bob as her only buyer; bob (6) and charlie (4) both bid
        uint256 sellId = _submit(alice, false, 1600, 10, bob);
        uint256 buyB = _submit(bob, true, 1610, 6, address(0));
        uint256 buyC = _submit(charlie, true, 1610, 4, address(0));

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = buyB;
        ids[2] = buyC;
        pool.batchCross(ids);

        // alice×bob evaluated; alice×charlie skipped (alice named bob);
        // bob×charlie evaluated (both BUY → later opens as no fill)
        assertEq(pool.matchCount(), 2, "blocked pair never became a match");

        _open(0); // alice × bob
        (bool matched0, uint64 price0, uint64 size0) = _fill(0, alicePk);
        assertTrue(matched0, "named pair fills in batch");
        assertEq(price0, 1605, "midpoint of 1600/1610");
        assertEq(size0, 6, "bob takes 6");

        _open(1); // bob × charlie (both BUY)
        (bool matched1,, uint64 size1) = _fill(1, bobPk);
        assertFalse(matched1, "same-side pair has no fill");
        assertEq(size1, 0, "zero fill");

        // alice's remaining dropped only by bob's 6: 10 - 6 = 4, charlie got nothing
        (,,,,, euint64 remA) = pool.getQuote(sellId);
        assertEq(decrypt(remA, address(pool), alicePk), 4, "blocked buyer consumed nothing");
    }

    function test_batchMutualTargetMismatchSkipped() public {
        // alice names bob, bob names charlie, charlie is open:
        // alice×bob and alice×charlie blocked, bob×charlie allowed via bob's name
        uint256 sellId = _submit(alice, false, 1600, 10, bob);
        uint256 bobBuy = _submit(bob, true, 1610, 6, charlie);
        uint256 charlieBuy = _submit(charlie, true, 1604, 4, address(0));

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellId;
        ids[1] = bobBuy;
        ids[2] = charlieBuy;
        pool.batchCross(ids);

        assertEq(pool.matchCount(), 1, "only bob x charlie is eligible");
        (uint256 qA, uint256 qB,,,) = pool.getMatch(0);
        assertEq(qA, bobBuy, "match is bob's buy");
        assertEq(qB, charlieBuy, "against charlie's buy");
    }

    function test_batchAllBlockedRevertsCounterpartyNotAllowed() public {
        uint256 sellId = _submit(alice, false, 1600, 10, bob);
        uint256 charlieBuy = _submit(charlie, true, 1610, 5, address(0));

        uint256[] memory ids = new uint256[](2);
        ids[0] = sellId;
        ids[1] = charlieBuy;
        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.batchCross(ids);
        assertEq(pool.matchCount(), 0, "no pair eligible");
    }

    function test_batchAllBlockedAmongSameMakerRevertsCounterpartyNotAllowed() public {
        // [alice targeted sell (names bob), alice open sell, charlie buy (names bob)]:
        // every cross-maker pair is blocked, so the revert names the counterparty rule (not SelfMatch)
        uint256 sellNamed = _submit(alice, false, 1600, 10, bob);
        uint256 sellOpen = _submit(alice, false, 1605, 10, address(0));
        uint256 charlieBuy = _submit(charlie, true, 1610, 5, bob);

        uint256[] memory ids = new uint256[](3);
        ids[0] = sellNamed;
        ids[1] = sellOpen;
        ids[2] = charlieBuy;
        vm.expectRevert(ZakuPool.CounterpartyNotAllowed.selector);
        pool.batchCross(ids);
    }

    function test_batchSameMakerStillRevertsSelfMatch() public {
        uint256 a = _submit(alice, false, 1600, 10, address(0));
        uint256 b = _submit(alice, true, 1610, 5, address(0));
        uint256[] memory ids = new uint256[](2);
        ids[0] = a;
        ids[1] = b;
        vm.expectRevert(ZakuPool.SelfMatch.selector);
        pool.batchCross(ids);
    }
}
