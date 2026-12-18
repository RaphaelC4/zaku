// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint32, externalEuint32} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

// ZamaBscConfig, not ZamaEthereumConfig: the Ethereum base reverts with
// ZamaProtocolUnsupported on chainId 97 (BSC testnet). See ZamaConfig.sol.
contract Counter is ZamaBscConfig {
    euint32 private _count;

    function getCount() external view returns (euint32) {
        return _count;
    }

    function increment(externalEuint32 inputEuint32, bytes calldata inputProof) external {
        euint32 value = FHE.fromExternal(inputEuint32, inputProof); // verify and import the encrypted input
        _count = FHE.add(_count, value); // add, still encrypted
        FHE.allowThis(_count); // let this contract reuse _count later
        FHE.makePubliclyDecryptable(_count); // let anyone decrypt it
    }
}
