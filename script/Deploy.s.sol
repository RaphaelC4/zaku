// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {ZakuPool} from "../src/ZakuPool.sol";

/// @notice Deploy ZakuPool to BSC testnet (chainId 97).
///
///         ZamaBscConfig resolves the FHEVM stack from block.chainid in the
///         constructor — on 97 it picks the BSC testnet addresses, on 31337
///         the local ones.
///
///         v5 adds three deployment parameters (all overridable by env):
///           ZAKU_ARBITER       — rules disputes, voids fake locks.
///                                Defaults to the deployer (the demo wallet),
///                                which is the honest testnet setup: one
///                                known operator, stated in the UI.
///           ZAKU_TOKEN         — confidential settlement token. Defaults to
///                                the Zama cUSDC wrapper on BSC testnet.
///           ZAKU_SETTLE_WINDOW — seconds from lock to refund-eligible.
///                                Defaults to 60 so the refund path is
///                                watchable in the demo; production would
///                                deploy 48–72h (docs/THREAT-MODEL.md §6).
///
///         Run (foundry auto-loads .env; the script reads the key itself):
///           forge script script/Deploy.s.sol \
///             --rpc-url bnb_smart_chain_testnet --broadcast
contract Deploy is Script {
    address internal constant DEFAULT_TOKEN = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    uint64 internal constant DEFAULT_SETTLE_WINDOW = 60;

    function run() external returns (ZakuPool pool) {
        uint256 pk = vm.envUint("ZAKU_PK");
        address deployer = vm.addr(pk);

        address arbiter = vm.envOr("ZAKU_ARBITER", deployer);
        address token = vm.envOr("ZAKU_TOKEN", DEFAULT_TOKEN);
        uint64 window = uint64(vm.envOr("ZAKU_SETTLE_WINDOW", uint256(DEFAULT_SETTLE_WINDOW)));

        vm.startBroadcast(pk);
        pool = new ZakuPool(arbiter, token, window);
        vm.stopBroadcast();

        console2.log("ZakuPool v5:", address(pool));
        console2.log("  arbiter:  ", arbiter);
        console2.log("  token:    ", token);
        console2.log("  window s: ", uint256(window));
    }
}
