// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @notice A minimal ERC-7984-shaped confidential token for LOCAL unit
///         tests. It is not a copy of Zama's cUSDCMock — it implements the
///         same observable contract surface ZakuPool relies on:
///
///           confidentialTransfer(address, euint64) returns (euint64)
///           confidentialBalanceOf(address) view returns (euint64)
///
///         plus `mint` so a test can shield a starting balance in cleartext.
///
///         Everything a test asserts is still a CIPHERTEXT: balances are
///         euint64 handles, the transfer amount is an euint64 handle, and
///         the only cleartext in this file is the mint amount (which the
///         real wrapper also takes in cleartext via `wrap`). Tests decrypt
///         through the FHEVM test harness, exactly like the fork suite.
///
///         Subtraction is saturating (select on >=), matching the real
///         wrapper's behaviour of never letting a balance wrap.
///
///         Inherits `ZamaBscConfig` exactly like ZakuPool does: the
///         coprocessor addresses live in EACH contract's own storage, so a
///         contract that never calls `setCoprocessor` has a zero coprocessor
///         address and its first FHE op reverts with "call to non-contract
///         address 0x0".
contract ConfidentialTokenMock is ZamaBscConfig {
    mapping(address => euint64) private _balances;
    mapping(address => bool) private _known;

    event Transfer(address indexed from, address indexed to, bytes32 amountHandle);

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

    /// @notice Move `amount` ciphertext from the caller to `to`. The amount
    ///         never appears in calldata as a number. Returns the recipient's
    ///         resulting balance handle (the real wrapper returns a handle —
    ///         see test/SettleFork.t.sol for why `returns (bool)` breaks ABI
    ///         validation on the live stack).
    function confidentialTransfer(address to, euint64 amount) external returns (euint64) {
        euint64 fromBal = _balanceOf(msg.sender);
        euint64 toBal = _balanceOf(to);

        euint64 newFrom = FHE.select(FHE.ge(fromBal, amount), FHE.sub(fromBal, amount), FHE.asEuint64(0));
        euint64 newTo = FHE.add(toBal, amount);

        FHE.allowThis(newFrom);
        FHE.allowThis(newTo);
        FHE.allow(newFrom, msg.sender);
        FHE.allow(newTo, to);

        _balances[msg.sender] = newFrom;
        _balances[to] = newTo;

        emit Transfer(msg.sender, to, euint64.unwrap(amount));
        return newTo;
    }

    function confidentialBalanceOf(address owner) external view returns (euint64) {
        return _balances[owner];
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
