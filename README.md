# AgentVault on HSK — SessionVault

Scoped, revocable session-key payments for AI agents on HSK Chain.
Built for the HSK Chain Horizon Hackathon (Seoul), track
**Agent Payments & A2A Settlement**.

An agent that can pay needs a key, and a raw key can spend everything.
SessionVault gives the agent a session key instead: the owner opens a
session with a per-transaction cap, a daily cap, an expiry, and a
recipient allowlist, funds it up front, and can revoke it instantly.
Unspent funds of a revoked or expired session are recoverable, so no
balance is ever stranded. Every payment, revocation, and recovery is an
on-chain event.

## Live on HSK mainnet

- **SessionVault:** `0x08664509c9db0596164a226f63cff8e1f9546a26`
  ([Blockscout](https://hsk.blockscout.com/address/0x08664509c9db0596164a226f63cff8e1f9546a26), source verified)
- **Deploy tx:** `0xe036fd473e2e463da555e1e3213eae880be0b56a5f85ac6425bd251d8dd8bfe9` (block 30620059, 0.55998 HSK)
- **Settlement token:** USDT `0xF1B50eD67A9e2CC94Ad3c477779E2d4cBfFf9029` (6 decimals)
- **End-to-end demo, 25 Nov 2026:** session created (caps 0.05/0.05 USDT,
  seller allowlisted), funded 0.05 USDT, agent paid 0.01 USDT, session
  revoked, a post-revoke payment reverted with `SessionAlreadyRevoked`,
  and the remaining 0.04 USDT was recovered to the owner. Full tx table
  in `MAINNET_DEPLOYMENT.md`.

## Quickstart

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge install foundry-rs/forge-std --no-commit
forge build
forge test        # 16 tests, all green
```

## Networks

| Network | Chain ID | RPC | Explorer |
|---|---|---|---|
| HSK mainnet | 177 | https://mainnet.hsk.xyz | https://hsk.blockscout.com |
| HSK testnet | 133 | https://testnet.hsk.xyz | https://testnet-explorer.hskchain.net |

## Deploy

The mainnet deployment above is final for this entry. Redeploying to
mainnet is a paid action and is not part of the normal flow.

```bash
# Testnet (deploys MockUSD as the settlement token)
forge script script/Deploy.s.sol:Deploy \
  --rpc-url hsk_testnet --account <KEYSTORE> --broadcast

# Mainnet (TOKEN must be a verified real bridged stablecoin on HSK mainnet)
TOKEN=0xF1B50eD67A9e2CC94Ad3c477779E2d4cBfFf9029 forge script script/Deploy.s.sol:Deploy \
  --rpc-url hsk_mainnet --account <KEYSTORE> --broadcast

# Verify (Blockscout)
forge verify-contract <VAULT> src/SessionVault.sol:SessionVault \
  --verifier blockscout --verifier-url https://hsk.blockscout.com/api \
  --constructor-args $(cast abi-encode "constructor(address)" <TOKEN>)
```

## Layout

- `src/SessionVault.sol` — the vault: scoped sessions, caps, allowlists,
  expiry, instant revoke, freeze, fund recovery, replay guard
- `src/MockUSD.sol` — test-only 6-decimal mock stablecoin (testnet demo only)
- `script/Deploy.s.sol` — deploy script (env `TOKEN`, keystore account)
- `test/SessionVault.t.sol` — 16 tests: caps, allowlist, revoke, expiry,
  order replay, freeze, daily reset, fund recovery
- `MAINNET_DEPLOYMENT.md` — mainnet deploy + demo proof with tx hashes
- `TESTNET_DEPLOYMENT.md` — testnet deploy + demo proof

## License

MIT — see `LICENSE`.
