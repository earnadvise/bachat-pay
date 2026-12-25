# BachatPay — Trustless Pay-Per-Call API Gateway

> Built with Arc Studio - money-powered apps in minutes

This is the **project memory** - what Arc Studio remembers about building this app.

---

## What This App Does

BachatPay is a USDC payments app on Arc — like GPay but onchain. It includes a pay/receive flow, goal-based savings vaults, and onchain ROSCA group savings (chit funds).

## Arc Mainnet Contracts
| Contract | Address |
|---|---|
| NanoPayGateway | 0xa5d6C4a683d18a0f38CB68eC5345B95a17DEf306 |
| BachatVault | 0x268c18C0367b1Bafc81C53f3C3EBA81C321ec130 |
| ChitFund | 0x18129a7d1F97e4BDda369AF67925e63B01536bF9 |

## Tech Stack

- Frontend: React 18, Vite, TypeScript, Tailwind CSS
- Web3: wagmi v2, viem v2, ConnectKit
- Contracts: Solidity 0.8.28 + Foundry. Sources in `contracts/`, unit tests in `contracts/test/*.t.sol`. Build with `bun run contracts:build` (`forge build`), test with `bun run contracts:test` (`forge test`).
- Wallet: injected (MetaMask, etc.)
- Chain: Arc Testnet (Chain ID: 5042002, imported from `viem/chains`)
- Token: USDC (6 decimals) (Address: 0x3600000000000000000000000000000000000000, Chain: Arc Testnet)
- Toasts: Sonner

## Key Files

- `src/App.tsx` - Main application logic
- `src/components/` - UI components
- `src/config.ts` - wagmi config (chains, connectors, transports)

## To Run

```bash
bun install
bun run dev
```

## Second-generation contracts (Arc mainnet, chain 5042)

- ChitFundV2: `0xAdFf6dAaDCE25b881de8597795A6520416A18D54` (deploy tx `0xa97469217e1ba40b6d9989ecca0a6b487c013e4d43b28adc4ea60e755c609f02`, verified on the explorer)
- BachatVaultV2: `0x5A35f8Fd8603Af37682245060901EeABf92FC70a` (deploy tx `0xa997b163f706dec84955c46fcda7ce7dbaa87ddb771eb50debacc7028242e35d`; fee recipient `0xAa81a036Bf5a2823dAA2Aadbcc66140fAb29CcE9`, fixed at deploy)
- Deployed by the owner wallet with Remix, compiler 0.8.34, optimizer 200 runs. Source equals `public/ChitFundV2_flat.sol` and `public/BachatVaultV2_flat.sol`.
- App wiring: `src/contractsV2.ts` (addresses and ABIs), `src/VaultTabV2.tsx`, `src/ChitFundV2Tab.tsx`, `src/ChitFundV2Detail.tsx`. The first-generation contracts (BachatVault `0x268c18C0367b1Bafc81C53f3C3EBA81C321ec130`, ChitFund `0x18129a7d1F97e4BDda369AF67925e63B01536bF9`) held $0 when checked on 2026-12-25, so the app no longer shows them. Their code stays in `src/VaultTab.tsx`, `src/ChitFundTab.tsx` and `contracts/`.
- Design notes: `contracts/ChitFundV2-design.md`, `contracts/BachatVaultV2-design.md`. Not independently audited.
