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
    function confidentialBalanceOf(address owner) external view returns (euint64);
    function confidentialTotalSupply() external view returns (euint64);
}

interface IACL {
    function allow(bytes32 handle, address account) external;
    function isAllowed(bytes32 handle, address account) external view returns (bool);
}

/// @notice v5 settlement gate: after both makers open a match, the seller
///         moves the EXACT fill-size ciphertext into the ZakuPool escrow
///         through cUSDCMock, posts the lock bond, and the fill only moves
///         again on a release, refund or arbiter ruling. No plaintext amount
///         ever appears in any transaction.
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
        // granted to them (and the seller can re-grant it for settlement)
        vm.prank(buyer);
        pool.reveal(0);
        vm.prank(seller);
        pool.reveal(0);
        (,,,, fillSize) = pool.getMatch(0);
    }

    /// @notice v5 on the LIVE Zama stack: the seller shields, the match is
    ///         opened, the fill ciphertext is moved to the pool, the lock
    ///         bond is posted, both makers attest the NGN leg, and a
    ///         STRANGER releases. End state: buyer holds the fill, seller is
    ///         down exactly the fill, the pool holds neither the ciphertext
    ///         nor the bond.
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

        // The wrapper computes on fillSize, so it needs its own ACL grant.
        // The ACL lets any address already on the handle re-grant it, and
        // reveal() granted the seller — so the seller authorizes the
        // settlement token, one line. Persistent and visible (Allowed event):
        // it reveals that handle H is spendable by the token, not what H is.
        bytes32 fillHandle = euint64.unwrap(fillSize);
        assertFalse(IACL(ACL).isAllowed(fillHandle, CUSDC), "token not allowed yet");
        vm.prank(seller);
        IACL(ACL).allow(fillHandle, CUSDC);
        assertTrue(IACL(ACL).isAllowed(fillHandle, CUSDC), "token allowed after grant");

        // Step 1 of the two-step lock: the token has no pull API, so the
        // seller pushes the ciphertext to the pool in their own tx.
        vm.deal(seller, 1 ether);
        vm.prank(seller);
        IConfidentialWrapper(CUSDC).confidentialTransfer(address(pool), fillSize);

        // Step 2: post the bond and open the escrow window. The bond is read
        // into a local first — `pool.LOCK_BOND()` inline would be an
        // external call, and it would eat the prank above it.
        uint256 bond = pool.LOCK_BOND();
        vm.prank(seller);
        pool.lockSettlement{value: bond}(0);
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

        euint64 fillSize = _matchAndGetFillSize();

        vm.prank(seller);
        IACL(ACL).allow(euint64.unwrap(fillSize), CUSDC);

        vm.deal(seller, 1 ether);
        vm.prank(seller);
        IConfidentialWrapper(CUSDC).confidentialTransfer(address(pool), fillSize);

        // bond read into a local first: `pool.LOCK_BOND()` inline would eat
        // the prank above it (it is an external call of its own)
        uint256 bond = pool.LOCK_BOND();
        vm.prank(seller);
        pool.lockSettlement{value: bond}(0);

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
}
