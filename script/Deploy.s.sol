// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Deploy ZakuPool to BSC testnet (chainId 97).
///
///         ZamaBscConfig resolves the FHEVM stack from block.chainid in the
///         constructor — on 97 it picks the BSC testnet addresses, on 31337
///         the local ones. No constructor args.
///
///         Run (foundry auto-loads .env; the script reads the key itself):
///           forge script script/Deploy.s.sol \
///             --rpc-url bnb_smart_chain_testnet --broadcast
contract Deploy is Script {
    function run() external returns (ZakuPool pool) {
        uint256 pk = vm.envUint("ZAKU_PK");
        vm.startBroadcast(pk);
        pool = new ZakuPool();
        vm.stopBroadcast();
    }
}
