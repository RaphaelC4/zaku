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

/// @notice Phase 2 settlement gate: after both makers open a match, the
///         seller moves the EXACT fill-size ciphertext to the buyer through
///         cUSDCMock. No plaintext amount ever appears in any transaction.
///
///         Open question this test answers empirically (office-hours
///         candidate): does the wrapper need its own ACL grant on the
///         pool's fillSize handle, or is the sender's grant enough?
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
        pool = new ZakuPool();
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

    function test_settlementOnLiveStack() public {
        _setup();
        _shield(seller, 100);

        euint64 fillSize = _matchAndGetFillSize();

        // Phase 1 proved both makers can DECRYPT fillSize. Settlement asks a
        // different question: can the seller USE the same ciphertext as a
        // transfer amount inside the wrapper contract?
        euint64 sellerBefore = IConfidentialWrapper(CUSDC).confidentialBalanceOf(seller);
        assertEq(decrypt(sellerBefore, CUSDC, sellerPk), 100, "seller shielded 100");

        // The wrapper computes on fillSize, so the wrapper needs its own ACL
        // grant. The ACL allows any address already on the handle to re-grant
        // it (ACL.allow: `isAllowed(handle, msg.sender)`), and reveal() —
        // consent-to-open — granted the seller — so the seller authorizes
        // the settlement token, one line, no pool involvement. This grant is
        // persistent and visible (an Allowed event): it reveals that handle H
        // is now spendable by the token, not what H is worth.
        bytes32 fillHandle = euint64.unwrap(fillSize);
        assertFalse(IACL(ACL).isAllowed(fillHandle, CUSDC), "token not allowed yet");
        vm.prank(seller);
        IACL(ACL).allow(fillHandle, CUSDC);
        assertTrue(IACL(ACL).isAllowed(fillHandle, CUSDC), "token allowed after grant");

        // NOTE: confidentialTransfer returns a handle (the resulting balance
        // ciphertext), not a bool. The interface must declare `returns (euint64)`;
        // declaring `returns (bool)` made solc's ABI validation revert with
        // empty data at the first instruction after the call (empirically
        // bisected on the live stack: settle_v4..v7).
        vm.prank(seller);
        IConfidentialWrapper(CUSDC).confidentialTransfer(buyer, fillSize);

        euint64 buyerAfter = IConfidentialWrapper(CUSDC).confidentialBalanceOf(buyer);
        euint64 sellerAfter = IConfidentialWrapper(CUSDC).confidentialBalanceOf(seller);
        uint256 buyerGot = decrypt(buyerAfter, CUSDC, buyerPk);
        assertEq(buyerGot, 6, "buyer received fill");
        uint256 sellerLeft = decrypt(sellerAfter, CUSDC, sellerPk);
        assertEq(sellerLeft, 94, "seller balance decremented");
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
