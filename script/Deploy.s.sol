// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/SessionVault.sol";
import "../src/MockUSD.sol";

/// @notice Deploy SessionVault (+ MockUSD on testnet) to HSK Chain.
///
///         Usage (NO keys in this repo — use a Foundry keystore account):
///           # testnet (deploys MockUSD, uses it as the settlement token)
///           forge script script/Deploy.s.sol:Deploy \
///             --rpc-url hsk_testnet --account <KEYSTORE> --broadcast
///           # mainnet (TOKEN env var MUST be a real bridged stablecoin
///           # address on HSK mainnet — verify it first, never guess it)
///           TOKEN=0x... forge script script/Deploy.s.sol:Deploy \
///             --rpc-url hsk_mainnet --account <KEYSTORE> --broadcast
///         Verify (Blockscout):
///           forge verify-contract <VAULT> src/SessionVault.sol:SessionVault \
///             --verifier blockscout --verifier-url https://hsk.blockscout.com/api \
///             --constructor-args $(cast abi-encode "constructor(address)" <TOKEN>)
contract Deploy is Script {
    function run() external {
        address token = vm.envOr("TOKEN", address(0));
        vm.startBroadcast();
        if (token == address(0)) {
            // Testnet path: deploy the mock settlement token.
            token = address(new MockUSD());
            console.log("MockUSD deployed:", token);
        }
        SessionVault vault = new SessionVault(token);
        vm.stopBroadcast();
        console.log("SessionVault deployed:", address(vault));
        console.log("Settlement token:", token);
    }
}
