// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @notice A minimal ERC-7984-shaped confidential token for LOCAL unit
///         tests. It is not a copy of Zama's cUSDCMock — it mirrors the
///         OBSERVABLE semantics of Zama's ERC7984Upgradeable
///         (protocol-apps v3.0.0) that ZakuPool relies on:
///
///           confidentialTransfer(address, euint64) returns (euint64)
///           confidentialTransferFrom(address, address, euint64) returns (euint64)
///           setOperator(address, uint48)
///           isOperator(address, address) view returns (bool)
///           confidentialBalanceOf(address) view returns (euint64)
///
///         plus `mint` so a test can shield a starting balance in
///         cleartext (the local equivalent of wrap).
///
///         Semantics mirrored from the real `_update`:
///         - saturating decrease: a short balance transfers 0 (select on
///           >=), it NEVER reverts and NEVER wraps — the returned handle
///           is `select(sufficient, amount, 0)`, the escrow receipt;
///         - `transferred` is granted PERSISTENTLY to from, to and this
///           contract (allow + allowThis), so a pool that receives a pull
///           can store the handle and spend it in a LATER transaction;
///         - operator checks: isOperator is `holder == spender ||
///           block.timestamp <= until`, exactly like the wrapper.
///
///         Documented divergence: an address that never held tokens has
///         no balance handle locally, and FHE ops on an uninitialized
///         handle revert in this stack — so the first touch MATERIALIZES
///         a real, ACL-allowed zero (treated as balance 0, saturating).
///         The live wrapper reads the mapping directly; what the live
///         chain does for a never-held `from` is verified against the
///         real contract in test/SettleFork.t.sol.
///
///         Everything a test asserts is still a CIPHERTEXT: balances are
///         euint64 handles, transfer amounts are euint64 handles, and the
///         only cleartext in this file is the mint amount. Tests decrypt
///         through the FHEVM test harness, exactly like the fork suite.
///
///         Inherits `ZamaBscConfig` exactly like ZakuPool does: the
///         coprocessor addresses live in EACH contract's own storage, so a
///         contract that never calls `setCoprocessor` has a zero coprocessor
///         address and its first FHE op reverts with "call to non-contract
///         address 0x0".
contract ConfidentialTokenMock is ZamaBscConfig {
    mapping(address => euint64) private _balances;
    mapping(address => bool) private _known;
    mapping(address => mapping(address => uint48)) private _operators;

    event Transfer(address indexed from, address indexed to, bytes32 amountHandle);
    event OperatorSet(address indexed holder, address indexed operator, uint48 until);

    /// @dev Cleartext shield — the local equivalent of mint + wrap.
    function mint(address to, uint64 amount) external {
        euint64 amountHandle = FHE.asEuint64(amount);
        FHE.allowThis(amountHandle);

        euint64 toBal = _balanceOf(to);
        euint64 newTo = FHE.add(toBal, amountHandle);
        FHE.allowThis(newTo);
        FHE.allow(newTo, to);
        _balances[to] = newTo;
    }

    /// @notice Mirror of ERC7984.setOperator: grant `operator` spending
    ///         rights over the caller's balance until `until`.
    function setOperator(address operator, uint48 until) external {
        _operators[msg.sender][operator] = until;
        emit OperatorSet(msg.sender, operator, until);
    }

    /// @notice Mirror of ERC7984.isOperator (including the self case).
    function isOperator(address holder, address spender) public view returns (bool) {
        return holder == spender || block.timestamp <= _operators[holder][spender];
    }

    /// @notice Move `amount` ciphertext from the caller to `to`. The
    ///         amount never appears in calldata as a number. Returns the
    ///         TRANSFERRED amount handle (the real wrapper's semantics —
    ///         select(sufficient, amount, 0), not the recipient balance).
    function confidentialTransfer(address to, euint64 amount) external returns (euint64) {
        require(FHE.isAllowed(amount, msg.sender), "token: caller not allowed on amount");
        return _update(msg.sender, to, amount);
    }

    /// @notice Mirror of ERC7984.confidentialTransferFrom: pull `amount`
    ///         from `to`'s operator-approved `from`. The pool uses this
    ///         inside lockSettlement; the returned handle is the escrow
    ///         receipt — 0 when the locker cannot cover the fill.
    function confidentialTransferFrom(address from, address to, euint64 amount) external returns (euint64) {
        require(FHE.isAllowed(amount, msg.sender), "token: caller not allowed on amount");
        require(isOperator(from, msg.sender), "token: not operator of from");
        return _update(from, to, amount);
    }

    function confidentialBalanceOf(address owner) external view returns (euint64) {
        return _balances[owner];
    }

    /// @dev The real wrapper's `_update`, point for point (minus
    ///      totalSupply/burn/hook paths this project never uses):
    ///      saturating decrease on `from`, increase on `to`, and the
    ///      exact grant set for the net `transferred` handle.
    function _update(address from, address to, euint64 amount) private returns (euint64 transferred) {
        euint64 fromBal = _balanceOf(from);
        ebool sufficient = FHE.ge(fromBal, amount);
        euint64 newFrom = FHE.select(sufficient, FHE.sub(fromBal, amount), FHE.asEuint64(0));
        FHE.allowThis(newFrom);
        FHE.allow(newFrom, from);
        _balances[from] = newFrom;

        transferred = FHE.select(sufficient, amount, FHE.asEuint64(0));

        euint64 toBal = _balanceOf(to);
        euint64 newTo = FHE.add(toBal, transferred);
        FHE.allowThis(newTo);
        FHE.allow(newTo, to);
        _balances[to] = newTo;

        FHE.allow(transferred, from);
        FHE.allow(transferred, to);
        FHE.allowThis(transferred);

        emit Transfer(from, to, euint64.unwrap(transferred));
    }

    /// @dev An address that has never held a balance has NO handle (a zero
    ///      bytes32), and FHE ops on an uninitialized handle revert — so the
    ///      first touch materialises a real, ACL-allowed zero.
    function _balanceOf(address who) private returns (euint64 bal) {
        if (_known[who]) return _balances[who];
        bal = FHE.asEuint64(0);
        FHE.allowThis(bal);
        _known[who] = true;
        _balances[who] = bal;
    }
}
