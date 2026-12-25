/**
 * wagmi configuration — ConnectKit defaultConfig for full mobile wallet support
 * Built with Arc Studio — https://studio.arc.io
 */

import { createConfig, http } from 'wagmi'
import { mainnet } from 'wagmi/chains'
import { arc } from 'viem/chains'
import { injected, walletConnect, coinbaseWallet, safe } from 'wagmi/connectors'

// Development only: tell Arc Studio's debug panel which RPC belongs to Arc (not loaded in production)
if (import.meta.env.DEV) void import('./tracing').then(m => m.registerChain(arc.id, arc.rpcUrls.default.http[0]))

// Free public WalletConnect project ID — enables Trust Wallet, Rainbow,
// MetaMask mobile, Uniswap, Zerion, 1inch, and 400+ more mobile wallets
const WC_PROJECT_ID = import.meta.env.VITE_WC_PROJECT_ID as string | undefined ?? 'b56e18d47c72ab683b10814fe9495694'

export const config = createConfig({
  chains: [arc, mainnet],
  connectors: [
    // Wait up to 1.5s for extensions that inject their wallet late after a refresh,
    // so the saved connection can be restored instead of showing "disconnected"
    injected({ shimDisconnect: true, unstable_shimAsyncInject: 1500 }),
    walletConnect({
      projectId: WC_PROJECT_ID,
      showQrModal: false,
      metadata: {
        name: 'BachatPay',
        description: 'USDC payments on Arc — like GPay but onchain',
        url: 'https://bachatpay.xyz',
        icons: ['https://bachatpay.xyz/icons/icon.svg'],
      },
    }),
    coinbaseWallet({
      appName: 'BachatPay',
      appLogoUrl: 'https://bachatpay.xyz/icons/icon.svg',
    }),
    safe(),
  ],
  transports: {
    [arc.id]: http('https://rpc.mainnet.arc.io'),
    [mainnet.id]: http('https://eth.llamarpc.com'),
  },
})
