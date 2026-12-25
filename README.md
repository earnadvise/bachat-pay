# BachatPay

A USDC payments and savings app on Arc mainnet, built for India. Enter amounts in rupees, pay or get paid by QR code or link, save toward goals, and run group savings committees (chit funds), all onchain. Live at [bachatpay.xyz](https://bachatpay.xyz).

Built with [Arc Studio](https://studio.arc.io)

## What it does

- **Payments:** send USDC to any wallet. Type the amount in rupees; the app locks the rupee rate for 60 seconds and re-checks it just before sending. Pay by QR code, wallet address or payment link.
- **Get paid:** show or print a QR code for your shop, and optionally request a fixed rupee amount.
- **Savings goals (Vault):** save toward a named goal with an optional target and unlock date. A 2% fee applies only if you withdraw before your unlock date. The exact fee is shown before you withdraw.
- **Committees (chit funds):** a group saves together in rounds. Each member locks a joining deposit that covers missed payments and is returned at the end. The pot goes to each member in turn.
- **Bridge:** move USDC to Arc from Base, Arbitrum, Optimism or Polygon.
- **History, contacts and bill splitting**, with a dark mode and an installable phone app (PWA).

The first versions of the Vault and committee contracts were replaced by the current ones. They hold no funds, and their code stays in the repository for reference.

## Status

Early stage. The contracts are deployed on Arc mainnet and verified on the Arc explorer. They have unit tests but have not had an independent security audit. Use small amounts.

## Tech stack

- React, Vite, TypeScript, Tailwind CSS
- wagmi, viem, ConnectKit
- Solidity, Foundry
- Circle App Kit (bridging); USDC on Arc mainnet (chain ID 5042)

## Development

### Prerequisites

- [Bun](https://bun.sh) v1 or later
- [Foundry](https://getfoundry.sh) (only for contract work)

### Install

```bash
bun install
```

### Environment variables

| Variable | Purpose | Required |
|---|---|---|
| `VITE_WC_PROJECT_ID` | WalletConnect project ID for mobile wallet connections | Optional (a default is built in) |
| `VITE_CLIENT_KEY` | Circle client key | Optional |
| `VITE_CLIENT_URL` | Circle client URL | Optional |

### Run, build and check

```bash
bun run dev          # start the app
bun run build        # production build
bun run check        # lint and type check
```

### Contracts

```bash
bun run contracts:build   # forge build
bun run contracts:test    # forge test
```

Contract sources are in `contracts/`. The second-generation contracts (`BachatVaultV2`, `ChitFundV2`) have design notes next to them.
