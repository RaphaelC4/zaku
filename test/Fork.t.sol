// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {StdFhevmChains} from "@fhevm/forge/StdFhevmChains.sol";
import {FHE, euint32, externalEuint32} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @dev Minimal FHE round-trip target, inlined in this test file: the
///      connectivity probe needs one encrypted add against the forked
///      coprocessor, and the 2026-12-22 audit correctly flagged the old
///      template Counter (dead src/ code whose value was made publicly
///      decryptable) as leftover. No public decryption here — the test
///      reads the result through the harness with the caller's key,
///      like every other suite.
contract ForkProbe is ZamaBscConfig {
    euint32 private _count;

    function add(externalEuint32 input, bytes calldata proof) external {
        euint32 value = FHE.fromExternal(input, proof);
        _count = FHE.add(_count, value);
        FHE.allowThis(_count);
        FHE.allow(_count, msg.sender); // the caller can read their running total
    }

    function count() external view returns (euint32) {
        return _count;
    }
}

/// @notice Phase 0 gate: fork real BSC testnet (chainId 97) and confirm the
/// FHEVM stack resolves. Reads a live FHEVM contract to prove connectivity.
contract ForkTest is TestFhevm {
    function test_forkBscTestnetAndRunFhe() public {
        // Fork BSC testnet through the fhevm handle (chain form required for
        // non-cleartext stacks — a bare URL fork refuses to point the stack).
        StdFhevmChains.FhevmChain memory chain = getFhevmChain("testnet", "bnb_smart_chain_testnet");
        assertEq(chain.chainId, 97, "wrong chain id");
        fhevm.createSelectFork(chain);

        // The FHEVM protocol contracts must be live at the documented addresses.
        // acl from docs.zama.org/protocol/.../chains-and-rpc (testnet, bnb_smart_chain_testnet).
        address acl = 0x9Adac873Ae2f737AF011f0778305Cff0B220ac36;
        assertTrue(acl.code.length > 0, "acl has no code on BSC testnet");

        // Full FHE round-trip against the real forked stack.
        ForkProbe probe = new ForkProbe();
        (address user, uint256 userPk) = makeAddrAndKey("probeUser");
        (externalEuint32 v, bytes memory proof) = encryptUint32(5, address(probe), user);
        vm.prank(user);
        probe.add(v, proof);
        assertEq(decrypt(probe.count(), address(probe), userPk), 5, "FHE round-trip failed on fork");
    }
}
