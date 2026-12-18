// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {StdFhevmChains} from "@fhevm/forge/StdFhevmChains.sol";
import {externalEuint32} from "encrypted-types/EncryptedTypes.sol";
import {Counter} from "../src/Counter.sol";

/// @notice Phase 0 gate: fork real BSC testnet (chainId 97) and confirm the
/// FHEVM stack resolves. Reads a live FHEVM contract to prove connectivity.
contract ForkTest is TestFhevm {
    Counter internal counter;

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
        counter = new Counter();
        (externalEuint32 v, bytes memory proof) = encryptUint32(5, address(counter), address(this));
        counter.increment(v, proof);
        assertEq(decryptPublic(counter.getCount()), 5, "FHE round-trip failed on fork");
    }
}
