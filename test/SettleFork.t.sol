// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {console} from "forge-std/console.sol";
import {StdFhevmChains} from "@fhevm/forge/StdFhevmChains.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {FHE, ebool, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

interface IUsdcMock {
    function mint(address to, uint256 amount) external;
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address owner) external view returns (uint256);
}

interface IConfidentialWrapper {
    function wrap(address to, uint256 amount) external;
    // Returns a handle (the resulting balance ciphertext), NOT a bool.
    // Declaring `returns (bool)` here made solc's ABI validation revert with
    // empty data at the first instruction after the call — the real return
    // word is a full FHE handle (0xfecd3b83…610500), which fails solc's
    // `word <= 1` bool check. Empirically confirmed on the live stack.
    function confidentialTransfer(address to, euint64 encryptedAmount) external returns (euint64);
    // v6 pull: the operator model + pull the pool's lockSettlement uses.
    // `transferred` is what actually moved (0 on shortfall — saturating).
    function confidentialTransferFrom(address from, address to, euint64 encryptedAmount) external returns (euint64);
    function setOperator(address operator, uint48 until) external;
    function isOperator(address holder, address spender) external view returns (bool);
    function confidentialBalanceOf(address owner) external view returns (euint64);
    function confidentialTotalSupply() external view returns (euint64);
}

interface IACL {
    function allow(bytes32 handle, address account) external;
    function isAllowed(bytes32 handle, address account) external view returns (bool);
}

/// @notice v6 settlement gate: after both makers open a match, the seller
///         approves the pool as token operator and `lockSettlement` PULLS
///         the EXACT fill-size ciphertext into the escrow in the same
///         transaction (atomic — no separate transfer step to front-run),
///         posting the lock bond. The fill only moves again on a release,
///         refund or arbiter ruling. No plaintext amount ever appears in
///         any transaction.
///
///         Replayed against the real deployed wrapper, ACL and cUSDC on BSC
///         testnet — the local mock stack cannot answer these questions.
contract SettleForkTest is TestFhevm {
    // BSC testnet (chainId 97) addresses — docs.zama.org/protocol/addresses
    address constant USDC = 0xF468c93b4F9c5Fc72698d0674B7C5c61ceD124DC;
    address constant CUSDC = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address constant ACL = 0x9Adac873Ae2f737AF011f0778305Cff0B220ac36;

    ZakuPool internal pool;
    address internal seller;
    uint256 internal sellerPk;
    address internal buyer;
    uint256 internal buyerPk;
    address internal charlie;

    function _setup() internal {
        StdFhevmChains.FhevmChain memory chain = getFhevmChain("testnet", "bnb_smart_chain_testnet");
        fhevm.createSelectFork(chain);
        pool = new ZakuPool(address(this), CUSDC, 3600);
        (seller, sellerPk) = makeAddrAndKey("seller");
        (buyer, buyerPk) = makeAddrAndKey("buyer");
        (charlie,) = makeAddrAndKey("charlie");
    }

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

    /// @dev seller (SELL quote) shields 100 USDC-mock into the wrapper.
    ///
    ///      The wrapper's total supply is a handle minted BEFORE the fork: the
    ///      local cleartext stack knows no plaintext for it, so the first
    ///      supply update inside `wrap` reverts (fhevm-forge README §12, the
    ///      "forkUnknown problem"). Declare its value from observable public
    ///      state: the wrapper's USDC backing (rate 1:1, 6 decimals) is a
    ///      public upper bound on the confidential supply. Nothing here reads
    ///      supply — every assertion is about balances — the declaration only
    ///      makes the handle computable. On the real chain no declaration is
    ///      needed; this is a fork-test harness concern, not protocol state.
    function _shield(address who, uint256 amount) internal {
        forkUnknown(IConfidentialWrapper(CUSDC).confidentialTotalSupply(), uint64(IUsdcMock(USDC).balanceOf(CUSDC)));

        vm.startPrank(who);
        IUsdcMock(USDC).mint(who, amount);
        IUsdcMock(USDC).approve(CUSDC, amount);
        IConfidentialWrapper(CUSDC).wrap(who, amount);
        vm.stopPrank();
    }

    function _matchAndGetFillSize() internal returns (euint64 fillSize) {
        uint256 buyId = _submit(buyer, true, 100, 6);
        uint256 sellId = _submit(seller, false, 90, 6);
        pool.matchQuotes(buyId, sellId);
        // consent-to-open: both makers reveal — only then is fillSize
        // granted to them (and the pool re-grants it to the token
        // itself, inside the pull)
        vm.prank(buyer);
        pool.reveal(0);
        vm.prank(seller);
        pool.reveal(0);
        (,,,, fillSize) = pool.getMatch(0);
    }

    /// @dev The v6 lock on the LIVE stack: the seller approves the pool
    ///      as token operator (once — gated on isOperator), then
    ///      `lockSettlement` pulls the fill and posts the bond in the
    ///      same transaction. No manual ACL grant, no push transfer:
    ///      the pool re-grants the fill handle to the token and stores
    ///      the returned handle as the escrow receipt.
    ///
    ///      The bond is read into a local first — `pool.LOCK_BOND()`
    ///      inline would be an external call, and it would eat the
    ///      prank above it.
    function _lockPull(uint256 matchId) internal {
        uint256 bond = pool.LOCK_BOND();
        vm.deal(seller, 1 ether);
        vm.startPrank(seller);
        if (!IConfidentialWrapper(CUSDC).isOperator(seller, address(pool))) {
            IConfidentialWrapper(CUSDC).setOperator(address(pool), type(uint48).max);
        }
        pool.lockSettlement{value: bond}(matchId);
        vm.stopPrank();
    }

    /// @notice v6 on the LIVE Zama stack: the seller shields, the match is
    ///         opened, `lockSettlement` PULLS the fill into the escrow in
    ///         the same transaction as the bond, both makers attest the
    ///         NGN leg, and a STRANGER releases. End state: buyer holds
    ///         the fill, seller is down exactly the fill, the pool holds
    ///         neither the ciphertext nor the bond.
    ///
    ///         This is the answer to the question the v4 test asked with a
    ///         direct transfer: can the pool hold the same ciphertext the
    ///         seller could spend, and hand it to the counterparty later?
    function test_escrowLockAndReleaseOnLiveStack() public {
        _setup();
        _shield(seller, 100);

        euint64 fillSize = _matchAndGetFillSize();

        euint64 sellerBefore = IConfidentialWrapper(CUSDC).confidentialBalanceOf(seller);
        assertEq(decrypt(sellerBefore, CUSDC, sellerPk), 100, "seller shielded 100");

        // Pre-lock: nobody has granted the token on the fill yet — v6
        // dropped the manual ACL grant entirely; lockSettlement does it.
        bytes32 fillHandle = euint64.unwrap(fillSize);
        assertFalse(IACL(ACL).isAllowed(fillHandle, CUSDC), "token not allowed yet");

        uint256 bond = pool.LOCK_BOND();
        _lockPull(0);

        // the pool re-granted the fill handle to the token INSIDE the
        // pull — visible as a persistent Allowed on the live ACL
        assertTrue(IACL(ACL).isAllowed(fillHandle, CUSDC), "pool granted the token inside the pull");
        assertEq(address(pool).balance, bond, "bond held by the pool");
        assertEq(pool.activeEscrow(), 1, "serial slot taken (matchId + 1)");

        // Neither maker can take it alone: release needs both attestations.
        vm.prank(charlie);
        vm.expectRevert(ZakuPool.SettlementIncomplete.selector);
        pool.releaseSettlement(0);

        vm.prank(seller);
        pool.confirmSettlement(0);
        vm.prank(buyer);
        pool.confirmSettlement(0);

        // permissionless — a stranger settles it
        vm.prank(charlie);
        pool.releaseSettlement(0);

        uint256 buyerGot = decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(buyer), CUSDC, buyerPk);
        assertEq(buyerGot, 6, "buyer received the fill");
        uint256 sellerLeft = decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(seller), CUSDC, sellerPk);
        assertEq(sellerLeft, 94, "seller balance decremented by exactly the fill");
        assertEq(address(pool).balance, 0, "bond returned to the locker");
        assertEq(pool.activeEscrow(), 0, "serial slot freed");
    }

    /// @notice The arbiter path on the LIVE stack: a buyer who claims the
    ///         NGN leg settled blocks the timeout refund, disputes instead,
    ///         and the arbiter rules — the fill moves, the bond returns.
    function test_arbiterRulesDisputeOnLiveStack() public {
        _setup();
        _shield(seller, 100);

        _matchAndGetFillSize();

        // v6: one action — approve (gated) + atomic pull + bond
        _lockPull(0);

        // the NGN payer claims they paid — from here the locker cannot take
        // the fill back, even after the window elapses
        vm.prank(buyer);
        pool.confirmSettlement(0);

        vm.warp(block.timestamp + pool.SETTLE_WINDOW());
        vm.expectRevert(ZakuPool.PayerClaimed.selector);
        pool.refundSettlement(0);

        // the locker disputes; the timeout is frozen until the arbiter rules
        vm.prank(seller);
        pool.disputeSettlement(0);
        vm.expectRevert(ZakuPool.EscrowNotLocked.selector);
        pool.refundSettlement(0);

        // this contract is the arbiter (demo deployment: deployer rules)
        pool.arbitrate(0, true);

        uint256 buyerGot = decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(buyer), CUSDC, buyerPk);
        assertEq(buyerGot, 6, "arbiter released the fill to the counterparty");
        assertEq(address(pool).balance, 0, "bond returned to the locker");
        assertEq(pool.activeEscrow(), 0, "serial slot freed");
    }

    function test_thirdPartyCannotSpendFill() public {
        _setup();
        _shield(seller, 100);

        euint64 fillSize = _matchAndGetFillSize();

        // charlie holds no tokens and no ACL on fillSize — must fail
        vm.prank(charlie);
        vm.expectRevert();
        IConfidentialWrapper(CUSDC).confidentialTransfer(charlie, fillSize);
    }

    /// @notice The audit's two escrow attacks replayed against the REAL
    ///         wrapper (the one deliberate fork run that pins down v6's
    ///         live semantics before redeploy): a locker who cannot cover
    ///         the fill, and a locker who has never held the token. The
    ///         wrapper must either reject the pull outright or saturate
    ///         it to a zero receipt — it must NEVER move someone else's
    ///         tokens, mint value, or leave the serial slot frozen. Both
    ///         outcomes are safe; this test records which one BSC
    ///         testnet actually implements (console.log), so THREAT-MODEL
    ///         6.2 can state it as observed, not assumed.
    function test_auditFakeLockCannotStealOrFreezeOnLiveStack() public {
        _setup();

        // --- scenario 1: locker holds SOME tokens (1) but not the fill (6)
        (address atkA, uint256 atkAPk) = makeAddrAndKey("atkA");
        (address atkB, uint256 atkBPk) = makeAddrAndKey("atkB");
        vm.deal(atkA, 1 ether);
        _shield(atkA, 1); // enough to prove saturation, not the fill

        uint256 buyId = _submit(atkA, true, 100, 6);
        uint256 sellId = _submit(atkB, false, 90, 6);
        pool.matchQuotes(buyId, sellId);
        vm.prank(atkA);
        pool.reveal(0);
        vm.prank(atkB);
        pool.reveal(0);

        uint256 bond = pool.LOCK_BOND();
        vm.startPrank(atkA);
        IConfidentialWrapper(CUSDC).setOperator(address(pool), type(uint48).max);
        bool locked;
        try pool.lockSettlement{value: bond}(0) {
            locked = true;
        } catch {
            locked = false;
        }
        vm.stopPrank();
        console.log("shortfall lock (1 USDC vs 6 fill) locked:", locked);

        if (locked) {
            // zero receipt: both attest, release resolves with nothing moving
            vm.prank(atkA);
            pool.confirmSettlement(0);
            vm.prank(atkB);
            pool.confirmSettlement(0);
            vm.prank(atkA);
            pool.releaseSettlement(0);

            (,,, ZakuPool.EscrowState st0,) = pool.escrows(0);
            assertEq(uint8(st0), uint8(ZakuPool.EscrowState.Released), "resolved without the arbiter");
            assertEq(pool.activeEscrow(), 0, "slot freed - the pool cannot be frozen");
            assertEq(
                decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(atkB), CUSDC, atkBPk),
                0,
                "attacker received nothing"
            );
        } else {
            // the wrapper rejected the pull outright: nothing was locked
            (,,, ZakuPool.EscrowState st0,) = pool.escrows(0);
            assertEq(uint8(st0), uint8(ZakuPool.EscrowState.None), "no escrow exists");
            assertEq(pool.activeEscrow(), 0, "no slot was taken");
        }
        // in BOTH outcomes: no mint, and the bond came home
        assertEq(
            decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(atkA), CUSDC, atkAPk), 1, "locker kept their 1"
        );
        assertEq(address(pool).balance, 0, "bond round-tripped");

        // --- scenario 2: a locker who has NEVER held the token ----------
        vm.warp(block.timestamp + pool.MATCH_COOLDOWN() + 1);
        (address atkC,) = makeAddrAndKey("atkC");
        (address atkD, uint256 atkDPk) = makeAddrAndKey("atkD");
        vm.deal(atkC, 1 ether);

        buyId = _submit(atkC, true, 100, 6);
        sellId = _submit(atkD, false, 90, 6);
        pool.matchQuotes(buyId, sellId);
        vm.prank(atkC);
        pool.reveal(1);
        vm.prank(atkD);
        pool.reveal(1);

        vm.startPrank(atkC);
        IConfidentialWrapper(CUSDC).setOperator(address(pool), type(uint48).max);
        bool locked2;
        try pool.lockSettlement{value: bond}(1) {
            locked2 = true;
        } catch {
            locked2 = false;
        }
        vm.stopPrank();
        console.log("never-held lock locked:", locked2);

        if (locked2) {
            vm.prank(atkC);
            pool.confirmSettlement(1);
            vm.prank(atkD);
            pool.confirmSettlement(1);
            vm.prank(atkC);
            pool.releaseSettlement(1);

            (,,, ZakuPool.EscrowState st1,) = pool.escrows(1);
            assertEq(uint8(st1), uint8(ZakuPool.EscrowState.Released), "resolved without the arbiter");
            assertEq(pool.activeEscrow(), 0, "slot freed");
            assertEq(
                decrypt(IConfidentialWrapper(CUSDC).confidentialBalanceOf(atkD), CUSDC, atkDPk),
                0,
                "release minted nothing"
            );
        } else {
            (,,, ZakuPool.EscrowState st1,) = pool.escrows(1);
            assertEq(uint8(st1), uint8(ZakuPool.EscrowState.None), "no escrow exists");
            assertEq(pool.activeEscrow(), 0, "no slot was taken");
        }
        assertEq(atkC.balance, 1 ether, "bond round-tripped");
        assertEq(address(pool).balance, 0, "pool holds nothing");
    }
}
