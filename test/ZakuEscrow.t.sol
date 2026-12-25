// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {ebool, euint64, externalEbool, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZakuPool} from "../src/ZakuPool.sol";
import {ConfidentialTokenMock} from "./mocks/ConfidentialTokenMock.sol";

/// @notice v6 settlement escrow: at lock time the pool PULLS the fill
///         from the locker in the same transaction (atomic, receipt-
///         attributed) and holds it until both makers attest, the window
///         expires, or the arbiter rules. Local unit suite — the same
///         flows are replayed against the live Zama cUSDC stack in
///         test/SettleFork.t.sol.
///
///         Roles here: `seller` locks the fill (they hold the crypto),
///         `buyer` is the counterparty, `charlie` is a stranger proving the
///         release/refund paths are permissionless, and THIS contract is the
///         arbiter (matching the demo deployment, where the deployer is the
///         arbiter).
contract ZakuEscrowTest is TestFhevm {
    uint64 internal constant WINDOW = 3600;

    ZakuPool internal pool;
    /// @dev Cached from `pool.LOCK_BOND()`: reading it inline is itself an
    ///      external call, and inside a `vm.expectRevert` block it would
    ///      consume the expectation instead of the call under test.
    uint256 internal bond;
    ConfidentialTokenMock internal token;

    address internal seller;
    uint256 internal sellerPk;
    address internal buyer;
    uint256 internal buyerPk;
    address internal charlie;

    function setUp() public override {
        super.setUp();
        token = new ConfidentialTokenMock();
        // arbiter = this test contract, so the suite can rule
        pool = new ZakuPool(address(this), address(token), WINDOW);
        bond = pool.LOCK_BOND();
        (seller, sellerPk) = makeAddrAndKey("seller");
        (buyer, buyerPk) = makeAddrAndKey("buyer");
        (charlie,) = makeAddrAndKey("charlie");
        vm.deal(seller, 1 ether);
        vm.deal(buyer, 1 ether);
        vm.deal(charlie, 1 ether);
    }

    // --- helpers ------------------------------------------------------------

    function _submit(address maker, bool side, uint64 price, uint64 size) internal returns (uint256 id) {
        EncryptedInput memory input = encryptValues(tvBool(side), tvUint64(price), tvUint64(size), address(pool), maker);
        vm.prank(maker);
        id = pool.submitQuote(
            input.externalEboolAt(0),
            input.externalEuint64At(1),
            input.externalEuint64At(2),
            input.inputProof(),
            uint64(block.timestamp + 1 hours)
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

    /// @dev buyer buys 6 @ 100, seller sells 6 @ 90 → overlap at 95, fill 6.
    ///      Seller shields 100 first, so after the fill they hold 94.
    function _trade() internal returns (uint256 matchId) {
        token.mint(seller, 100);
        uint256 buyId = _submit(buyer, true, 100, 6);
        uint256 sellId = _submit(seller, false, 90, 6);
        pool.matchQuotes(buyId, sellId);
        _open(0);
        return 0;
    }

    /// @dev A second, independent match on the same pair (rate limit needs
    ///      a 15s gap — warp first). Left SEALED: the caller decides whether
    ///      to open it, because `lockSettlement` refuses a match neither
    ///      maker has revealed.
    function _secondMatch() internal returns (uint256 matchId) {
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN() + 1);
        uint256 buyId = _submit(buyer, true, 100, 6);
        uint256 sellId = _submit(seller, false, 90, 6);
        pool.matchQuotes(buyId, sellId);
        return 1;
    }

    /// @dev The v6 lock exactly as the demo does it: the seller approves
    ///      the pool as token operator (once — gated on isOperator, so
    ///      repeat locks skip it), then `lockSettlement` PULLS the fill
    ///      and posts the bond in the same transaction. No separate
    ///      transfer step, no ACL grant: attribution is the pull's own
    ///      returned handle (the escrow receipt).
    function _lock(uint256 matchId) internal {
        vm.startPrank(seller);
        if (!token.isOperator(seller, address(pool))) {
            token.setOperator(address(pool), uint48(type(uint48).max));
        }
        pool.lockSettlement{value: bond}(matchId);
        vm.stopPrank();
    }

    function _sellerBal() internal returns (uint64) {
        return decrypt(token.confidentialBalanceOf(seller), address(token), sellerPk);
    }

    function _buyerBal() internal returns (uint64) {
        return decrypt(token.confidentialBalanceOf(buyer), address(token), buyerPk);
    }

    function _state(uint256 matchId) internal view returns (ZakuPool.EscrowState s) {
        (,,, s,) = pool.escrows(matchId);
    }

    // --- release ------------------------------------------------------------

    function test_releaseAfterMutualAttestation() public {
        _trade();
        _lock(0);
        assertEq(_sellerBal(), 94, "fill is with the pool");

        vm.prank(seller);
        pool.confirmSettlement(0);
        vm.prank(buyer);
        pool.confirmSettlement(0);

        // permissionless: a stranger releases
        vm.prank(charlie);
        pool.releaseSettlement(0);

        assertEq(_buyerBal(), 6, "buyer received the fill");
        assertEq(_sellerBal(), 94, "seller balance untouched by release");
        assertEq(address(pool).balance, 0, "bond returned to locker");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Released), "terminal");
    }

    function test_releaseRequiresMutualAttestation() public {
        _trade();
        _lock(0);

        vm.expectRevert(ZakuPool.SettlementIncomplete.selector);
        pool.releaseSettlement(0);

        vm.prank(seller);
        pool.confirmSettlement(0);
        vm.expectRevert(ZakuPool.SettlementIncomplete.selector);
        pool.releaseSettlement(0);

        vm.prank(buyer);
        pool.confirmSettlement(0);
        vm.prank(charlie);
        pool.releaseSettlement(0);
        assertEq(_buyerBal(), 6, "both attestations open the release");
    }

    function test_lockPullStoresReadableReceipt() public {
        _trade();
        _lock(0);

        // v6: the pull's returned handle IS the escrow receipt, and BOTH
        // makers can read it — the buyer checks it against the fill
        // before paying fiat, and disputes if it came up short.
        (,,,, euint64 receipt) = pool.escrows(0);
        assertEq(decrypt(receipt, address(token), buyerPk), 6, "buyer reads receipt");
        assertEq(decrypt(receipt, address(token), sellerPk), 6, "seller reads receipt");
        // the fill left the seller's balance in the SAME transaction as
        // the bond — there is no in-flight window to front-run.
        assertEq(_sellerBal(), 94, "pulled atomically with the lock");
    }

    // --- lock guards --------------------------------------------------------

    function test_lockGuards() public {
        _trade();

        vm.prank(seller);
        vm.expectRevert(ZakuPool.InvalidMatch.selector);
        pool.lockSettlement{value: bond}(99);

        vm.prank(seller);
        vm.expectRevert(ZakuPool.WrongBond.selector);
        pool.lockSettlement{value: bond - 1}(0);

        vm.prank(charlie);
        vm.expectRevert(ZakuPool.NotMaker.selector);
        pool.lockSettlement{value: bond}(0);

        // match 1 exists but neither maker opened it — the locker would not
        // know the fill handle they are supposed to have moved
        _secondMatch();
        vm.prank(seller);
        vm.expectRevert(ZakuPool.NotOpened.selector);
        pool.lockSettlement{value: bond}(1);

        _lock(0);

        vm.prank(seller);
        vm.expectRevert(ZakuPool.EscrowExists.selector);
        pool.lockSettlement{value: bond}(0);
    }

    // --- refund -------------------------------------------------------------

    function test_refundAfterWindow() public {
        _trade();
        _lock(0);

        vm.expectRevert(ZakuPool.WindowNotExpired.selector);
        pool.refundSettlement(0);

        vm.warp(block.timestamp + WINDOW);
        uint256 sellerEthBefore = seller.balance;

        vm.prank(charlie);
        pool.refundSettlement(0);

        assertEq(_sellerBal(), 100, "fill returned to the locker");
        assertEq(seller.balance, sellerEthBefore + bond, "bond returned");
        assertEq(address(pool).balance, 0, "pool holds nothing");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Refunded), "terminal");
    }

    function test_refundBlockedByCounterpartyClaim() public {
        _trade();
        _lock(0);

        // the NGN payer claims they paid — the locker cannot take it back
        vm.prank(buyer);
        pool.confirmSettlement(0);

        vm.warp(block.timestamp + WINDOW);
        vm.expectRevert(ZakuPool.PayerClaimed.selector);
        pool.refundSettlement(0);

        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Locked), "still locked");
    }

    function test_refundBlockedByMutualAttestation() public {
        _trade();
        _lock(0);

        vm.prank(seller);
        pool.confirmSettlement(0);
        vm.prank(buyer);
        pool.confirmSettlement(0);

        vm.warp(block.timestamp + WINDOW);
        vm.expectRevert(ZakuPool.MutualAttested.selector);
        pool.refundSettlement(0);

        // and the mutual attestations do open the release instead
        vm.prank(charlie);
        pool.releaseSettlement(0);
        assertEq(_buyerBal(), 6, "released instead of refunded");
    }

    // --- dispute + arbiter --------------------------------------------------

    function test_disputeFreezesTimeoutThenArbiterReleases() public {
        _trade();
        _lock(0);

        vm.prank(buyer);
        pool.disputeSettlement(0);
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Disputed), "frozen");

        vm.warp(block.timestamp + WINDOW);
        vm.expectRevert(ZakuPool.EscrowNotLocked.selector);
        pool.refundSettlement(0);

        pool.arbitrate(0, true);

        assertEq(_buyerBal(), 6, "arbiter released to the counterparty");
        assertEq(address(pool).balance, 0, "bond returned to locker");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Released), "terminal");
    }

    function test_arbiterCanRefundWithoutDispute() public {
        _trade();
        _lock(0);

        pool.arbitrate(0, false);

        assertEq(_sellerBal(), 100, "fill back to the locker");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Refunded), "terminal");
    }

    function test_onlyArbiterCanRule() public {
        _trade();
        _lock(0);

        vm.prank(charlie);
        vm.expectRevert(ZakuPool.NotArbiter.selector);
        pool.arbitrate(0, true);

        vm.prank(seller);
        vm.expectRevert(ZakuPool.NotArbiter.selector);
        pool.voidEscrow(0);

        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Locked), "untouched");
        assertEq(address(pool).balance, bond, "bond still held");
    }

    function test_voidSlashesBondToCounterparty() public {
        _trade();
        _lock(0);

        uint256 buyerEthBefore = buyer.balance;

        // v6: even a lock that DID pull a real receipt can be voided by
        // the arbiter (the trusted-role mistake stated in THREAT-MODEL
        // 6.2): bond to the counterparty, the fill does NOT move (it
        // stays in the pool), slot reopens
        vm.expectEmit(true, false, false, true);
        emit ZakuPool.SettlementVoided(0, buyer);
        pool.voidEscrow(0);

        assertEq(buyer.balance, buyerEthBefore + bond, "bond slashed");
        assertEq(address(pool).balance, 0, "pool holds nothing");
        assertEq(_sellerBal(), 94, "fill untouched by a void");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Voided), "terminal");
    }

    // --- parallel escrows (v7: no global slot) -------------------------------

    /// @dev A dispute on match 0 freezes ONLY match 0. Match 1 can lock,
    ///      settle and release while match 0 stays disputed (the two-wallet
    ///      grief from the review can no longer block the rest of the pool).
    function test_parallelEscrowsSettleIndependently() public {
        _trade();
        _lock(0);

        vm.prank(buyer);
        pool.disputeSettlement(0);
        vm.warp(block.timestamp + WINDOW);
        vm.expectRevert(ZakuPool.EscrowNotLocked.selector);
        pool.refundSettlement(0); // frozen: only the arbiter can end match 0

        // second match locks and settles while match 0 is frozen
        uint256 second = _secondMatch();
        _open(second);
        _lock(second);
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Disputed), "match 0 still frozen");
        assertEq(uint8(_state(1)), uint8(ZakuPool.EscrowState.Locked), "match 1 locked in parallel");
        assertEq(address(pool).balance, bond * 2, "both bonds held independently");

        vm.prank(seller);
        pool.confirmSettlement(1);
        vm.prank(buyer);
        pool.confirmSettlement(1);
        vm.prank(charlie);
        pool.releaseSettlement(1);

        assertEq(_buyerBal(), 6, "match 1 released while match 0 is disputed");
        assertEq(address(pool).balance, bond, "only match 0's bond remains");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Disputed), "match 0 untouched");

        // and the arbiter can still end match 0 on its own
        pool.arbitrate(0, true);
        assertEq(_buyerBal(), 12, "match 0 released by the arbiter");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Released), "match 0 terminal");
        assertEq(address(pool).balance, 0, "all bonds returned");
    }

    function test_terminalEscrowNeverRelocks() public {
        _trade();
        _lock(0);
        vm.prank(seller);
        pool.confirmSettlement(0);
        vm.prank(buyer);
        pool.confirmSettlement(0);
        vm.prank(charlie);
        pool.releaseSettlement(0);

        uint256 second = _secondMatch();
        _open(second);
        _lock(second);
        assertEq(uint8(_state(1)), uint8(ZakuPool.EscrowState.Locked), "new match locks");
        assertEq(uint8(_state(0)), uint8(ZakuPool.EscrowState.Released), "old escrow stays terminal");

        // the terminal match can never be locked again
        vm.prank(seller);
        vm.expectRevert(ZakuPool.EscrowExists.selector);
        pool.lockSettlement{value: bond}(0);
    }
}
