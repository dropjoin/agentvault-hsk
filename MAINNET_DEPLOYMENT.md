# HSK Chain Mainnet Deployment — 25 Nov 2026

Deployed a day early (plan said 26–27 Nov) on the user's direct "gass" order, 25 Nov 13:12 WIB.

## Contract

- **SessionVault:** `0x08664509c9db0596164a226f63cff8e1f9546a26`
- **Deploy tx:** `0xe036fd473e2e463da555e1e3213eae880be0b56a5f85ac6425bd251d8dd8bfe9`
- **Block:** 30620059, status success (type 2)
- **Chain:** HSK mainnet, chain ID 177, RPC https://mainnet.hsk.xyz
- **Explorer:** https://hsk.blockscout.com/address/0x08664509c9db0596164a226f63cff8e1f9546a26
- **Verified on Blockscout:** yes (forge verify-contract, Response OK, ABI + ContractName "SessionVault" confirmed via API after queue)

Note: the vault address is identical to the testnet MockUSD address — same deployer, same nonce 0, different chain. Different contract on a different chain; not a collision.

## Settlement token (verified live before deploy)

- **USDT** `0xF1B50eD67A9e2CC94Ad3c477779E2d4cBfFf9029` — Tether USD, 6 decimals, totalSupply ~$1.17M, 5,187 holders
- On-chain checks after deploy: `TOKEN()` returns the USDT address, `owner()` returns the deployer
- USDC.e was rejected (only ~$1,796 supply, 66 holders) — see PLAN.md 25 Nov entry

## Cost

- Gas used 1,119,806 at 500.000000001 gwei = **0.55998 HSK**
- Deployer `0xa09b24bced654d777cc5d49e54def61b83d438a1` (hsk-testnet-deployer keystore): 4.14557 → **3.58559 HSK**
- Dry-run simulation passed first (1,455,747 gas est.), then broadcast

## Code deployed

- src/SessionVault.sol with `recoverSessionFunds` (self-review round 2 fix, 25 Nov) + `fundSession` checks-effects-interactions reorder
- Tests green before deploy: 16/16 (forge test)
- The already-deployed TESTNET vault (0xce0f…) does NOT have recoverSessionFunds; mainnet is the first deployment with the fix

## Command used

```
TOKEN=0xF1B50eD67A9e2CC94Ad3c477779E2d4cBfFf9029 forge script script/Deploy.s.sol:Deploy \
  --rpc-url hsk_mainnet --account hsk-testnet-deployer \
  --password-file ~/workspace/hsk-horizon/.keystore-password --broadcast
```

## Still open

- **Mainnet A2A demo payment needs real USDT in the deployer wallet** (currently 0 USDT). Deploy + verification alone satisfy the DoraHacks mainnet-deployment requirement; a live demo payment (create session → fund → agent pay → revoke) needs the user to fund USDT to the deployer first.
- DoraHacks build submission still owed before 3 Dec 11:00 WIB.

## Swap: 1 HSK -> USDT (25 Nov 2026, ~13:55 WIB, user order "swap aja hsknya ke usdt dikit")

- Route: HSKSwap (Uniswap V3 fork), WHSK/USDT 0.3% pool 0x4ff515761864e7838B0AdB8b5b2B8B7A068905dC (pool holds ~$420k/side — deep, quote = market rate)
- Router: SwapRouter02 0x2c16f75b95Cf1390c328aB70e2CEE7f4b80bD8F3, QuoterV2 0x603f70466fDdbE3F238220B9a74FFF419a2BbFDD, WHSK 0xB210D2120d57b758EE163cFfb43e73728c471Cf1 (all verified on-chain: code present, factory()/WETH9() correct)
- **GOTCHA (fork difference): HSKSwap's `exactInputSingle` uses a 7-field struct WITHOUT deadline — `(address,address,uint24,address,uint256,uint256,uint160)`, selector 0x04e45aaf.** The canonical 8-field struct (with deadline, selector 0x414bf389) REVERTS, as does the flat `exactInput` struct form. Found by decoding a successful on-chain swap (tx 0xf798fdad…) + 4byte.directory lookup. Always use the 7-field form on HSKSwap.
- Quote (QuoterV2 + eth_call both): 1 HSK -> 80,551 USDT base units (0.080551 USDT), ~market rate, no price impact
- Txs: wrap 1 HSK->WHSK 0xc1ed0fda28a50109e24c1dcd7efb9a42d2ac05d537f9b6169be3ea1d8f04e8b4 (51,856 gas) -> approve router 0xf37d2ca2a7d69fff9390c26af19ce87f7518ddd2c7386871d2a6b13e7a18189d -> swap 0x0ef1404d339e4dba585455b368c2ee9acb865af4b7f1f5d3e52a86f93672f1b2 (block 30621263, 112,930 gas, status 1)
- Result: **+0.080551 USDT** in deployer, WHSK 0, router allowance left 0 (fully consumed — nothing to revoke), HSK 3.58559 -> **2.48005 HSK** (1 HSK swapped + ~0.1055 HSK gas for 3 txs)

## Mainnet A2A demo end-to-end (25 Nov 2026, ~14:05-14:15 WIB, same day as deploy)

Session 0 on mainnet vault, settlement USDT, seller = user's wallet 0xaf9c97a908Cc612d2A59c27BfAe8ABB51be6445E (…6445E). All steps verified live via RPC.

| Step | Tx | Block | Result |
|---|---|---|---|
| Agent gas top-up 0.1 HSK (deployer -> agent) | 0xaae5ee1ca919c13b75c06a7b1bf1fb1071340ae0f2a89fc8ff900c6e6a927896 | 30621296 | ok |
| Create session 0 (agent 0xf12C…, perTx 0.05 / daily 0.05 USDT, 7-day expiry, seller allowlisted) | 0x88c1de5e72443241e497c96515eb207eb3c30ef5a9fcf7488dd05afeed58d398 | 30621301 | ok, SessionCreated |
| Approve USDT -> vault 0.05 | 0xaf8c20d6a49e045a19a3d4e45059999e35439886ad0679893093b67a81b65adf | — | ok |
| Fund session 0.05 USDT | 0x4f1b6d3b8ca3cdc94f89952e6c123f248e3b7bd4a2e19009399f5b737fbc0820 | 30621312 | ok, vault 0.05 USDT |
| Agent gas top-up #2 0.1 HSK (first pay est. 0.146 HSK gas — 0.1 was not enough) | 0x8fd91bdb1f6a206a2a4f31d24c8371c737a2fa6f168fe2f7f54443f72aa6fa63 | — | ok |
| Agent pay 0.01 USDT to …6445E (order-1) | 0x19b401b08ce75c118591539a07050a04b8d68c1579e235a1c76a1d8a35669ec4 | 30621334 | ok, Payment event, seller +0.01 USDT |
| Revoke session 0 | 0x4196b659f06fbeb2cdd08373b1c0e2fe889255b1c57b74e087112017116a22f5 | 30621340 | ok, isSessionUsable=false |
| Post-revoke pay (order-2) | — (no tx) | — | REVERTS SessionAlreadyRevoked (0x0b3e2fbf) — guard proven |
| recoverSessionFunds(0) — 0.04 USDT back to deployer | 0x68a09cf1a5c04827e1f8aa48df2b86d7a208ccaa099e7e982e521d8d9c488ee5 | 30621349 | ok, SessionFundsRecovered, vault 0 USDT |

Final balances: deployer 2.0467 HSK + 0.070551 USDT; agent 0.1275 HSK; vault 0 USDT; deployer->vault USDT allowance 0; router WHSK allowance 0 (nothing left to revoke anywhere).
Demo cost: ~0.433 HSK gas (deployer) + ~0.0725 HSK (agent) + 0.01 USDT actually paid to the user's wallet.
