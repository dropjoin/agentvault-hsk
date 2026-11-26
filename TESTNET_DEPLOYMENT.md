# HSK Chain Testnet Deployment — 23 Nov 2026

Testnet milestone (PLAN.md §4, 23–24 Nov): DONE. Chain 133, RPC https://testnet.hsk.xyz.

## Funding
- User claimed the official faucet (hsk.xyz/faucet): 0.1 tHSK to deployer,
  balance verified via RPC before deploy. NOTE: the tx link the user pasted
  (0x7a7a56…92e8f) has 65 hex chars — one too many for a valid tx hash —
  so it could not be looked up on the explorer; the 0.1 tHSK arrival itself
  is verified on-chain via RPC, the pasted hash just has a copy typo.
- NOTE: thirdweb faucet was NOT used (Connect-Wallet only, no address field).
  The working faucet is hsk.xyz/faucet (paste address, "Send Me 1 HSK").

## Contracts (both VERIFIED on Blockscout testnet explorer)
- MockUSD (6-decimal test stablecoin, test-only): 0x08664509c9db0596164a226f63cff8e1f9546a26
  deploy tx 0x79e8b0453b059d78e9822425db8662976ee6412d892831b33e1216ed0c0257b1
  https://testnet-explorer.hskchain.net/address/0x08664509c9db0596164a226f63cff8e1f9546a26
- SessionVault (settlement token = MockUSD): 0xce0fffa1a7832ce011b669e087e8d6e893c427a9
  deploy tx 0xb174ec6fad9cb221b6d4bd37c15afe3af6ca0c09c3d7b949d63873f60b9a0fa5 (block 36126848)
  https://testnet-explorer.hskchain.net/address/0xce0fffa1a7832ce011b669e087e8d6e893c427a9

## Accounts (testnet-only keystores in ~/.foundry/keystores/)
- Deployer/owner: 0xa09b24bced654d777cc5d49e54def61b83d438a1 (hsk-testnet-deployer)
- Buyer-agent key: 0xf12C703b1e3522FF7fCdEaC5854d7200238757CC (hsk-testnet-agent)
- Seller-agent (recipient, no key): 0x000000000000000000000000000000000000bEEF

## A2A demo end-to-end (session 0, all on-chain, all verified)
- Agent funded with 0.005 tHSK gas: 0xd2bb832f201a0ebe3cb60a73d5d7f6f7c83fc82c8349a332ce3ec615aa96f03e
- Mint 10.00 mUSD to deployer: 0x7cc40d351a2cec24e50769c0adfd161e4a11545c9c0a2feab1d76010b5701535
- Approve vault: 0xd365475437495a6dc8c9e0807d7b9991fae1b2c1772d4603b39f19dbf8b7036f
- Create session (agent, perTx 0.50 / daily 5.00 mUSD, 7-day expiry, seller allowlisted): 0xa45a19b676af55275a34281fc199f9edaae88881617acbf342a2e2fbf6222344
- Fund session 5.00 mUSD: 0x0a4c1c35eb4a8db7366541ecdfc1ce5b344f20d9ebac64389621ad03635246cd
- Agent pays seller 0.40 mUSD (order-1): 0x1e0d9e865fa0f58e00ba3f2c46d51641ad183f14eaca8495b46726db8a5aeb59 (block 36126874)
  Verified: seller balance 400000, session balance 4600000, remaining today 4600000, usable true.
- Owner revokes session: 0x9cf7ec97e0862fc1b44415e4fc783c5a748f74a22e6adfb1bb0eedfbca4fabf7
  Verified: isSessionUsable false; agent pay after revoke reverts SessionAlreadyRevoked (eth_call).

## Tests
- forge test: 12/12 pass (run before deploy, 23 Nov).

## Next (PLAN.md §4) — all done; mainnet is live, see MAINNET_DEPLOYMENT.md
- 25 Nov: verify real mainnet settlement stablecoin on hsk.blockscout.com. — DONE 25 Nov: USDT 0xF1B50eD67A9e2CC94Ad3c477779E2d4cBfFf9029 (6 des, 5.187 holder, ~$1,17 jt supply, terverifikasi, transfer aktif). USDC.e ditolak (66 holder, ~$1.796 supply).
- 25 Nov self-review round 2 (same finding as Aevum): `recoverSessionFunds` ADDED to src/SessionVault.sol + 4 tests (suite now 16/16); `fundSession` reordered to checks-effects-interactions (credit before transferFrom). NOTE: the already-deployed TESTNET vault (0xce0f…) does NOT have this function — testnet demo stays valid as-is; the fix went into the MAINNET deploy.
- MAINNET deploy (chain 177): DONE 25 Nov (a day early; deployer funded
  with 4.14557 HSK mainnet by user, tx 0xee102afdb61b79a93612f7bef9d292b9c8d9459922b34c3d3ec4bb241ef81b74).
  SessionVault `0x08664509c9db0596164a226f63cff8e1f9546a26`, verified, demo complete.
- Verification note: first forge verify-contract attempt timed out on the
  Blockscout /api endpoint; retry with `timeout 150` succeeded for both
  contracts. If it hangs again, retry — the endpoint itself is reachable.
