/**
 * BachatPay — Daily USDC payments on Arc. Like GPay, but onchain.
 * Built with Arc Studio — https://studio.arc.io
 */

import LandingPage from './LandingPage'
import { CONTRACTS } from './contracts'
import { V2 } from './contractsV2'
import { useState, useCallback, useEffect, useRef } from 'react'
import { ConnectKitButton, useModal } from 'connectkit'
import {
  useAccount, useChainId, useSwitchChain,
  useReadContract, useWriteContract, useWaitForTransactionReceipt,
  useConnectorClient, useConnect, useConnectors, useConfig,
} from 'wagmi'
import { getAccount, reconnect as reconnectWallet } from 'wagmi/actions'
import { erc20Abi, parseUnits, formatUnits, isAddress } from 'viem'
import { arc } from 'viem/chains'
import { toast } from 'sonner'
import {
  Send, QrCode, History, ArrowDownLeft, Star, StarOff,
  Copy, Share2, ExternalLink, Loader2, CheckCircle2, ScanLine,
  Users, ChevronRight, Zap, X, Wallet, PiggyBank as PiggyBankIcon,
  BookUser, Trash2, TrendingUp, TrendingDown, ArrowUpRight, Info,
} from 'lucide-react'
import { TokenUSDC } from '@web3icons/react'
import { QRCodeSVG } from 'qrcode.react'
import { Html5Qrcode } from 'html5-qrcode'
import { buildShareLink } from './lib/share'
import { lazy, Suspense } from 'react'
const VaultTab = lazy(() => import('./VaultTab'))
const ChitFundTab = lazy(() => import('./ChitFundTab'))
const VaultTabV2 = lazy(() => import('./VaultTabV2'))
const ChitFundV2Tab = lazy(() => import('./ChitFundV2Tab'))
import { AppKit } from '@circle-fin/app-kit'
import { createViemAdapterFromProvider } from '@circle-fin/adapter-viem-v2'
import type { EIP1193Provider } from 'viem'
import { base, arbitrum, optimism, polygon } from 'viem/chains'
import type { Chain } from 'viem'

// ── Constants ─────────────────────────────────────────────────────────────────
const ARC_CHAIN_ID = arc.id // 5042
const USDC_ADDRESS = '0x3600000000000000000000000000000000000000' as const
const USDC_DECIMALS = 6
const EXPLORER = 'https://explorer.arc.io'
const ARC_EXPLORER_API = 'https://explorer.arc.io/api/v2'

const glass = {
  card: {
    background: 'rgba(255,255,255,0.72)',
    backdropFilter: 'blur(24px) saturate(180%)',
    WebkitBackdropFilter: 'blur(24px) saturate(180%)',
    border: '1px solid rgba(255,255,255,0.72)',
    boxShadow: '0 8px 32px rgba(18,45,69,0.08), inset 0 1px 0 rgba(255,255,255,0.55)',
  } as React.CSSProperties,
  inner: {
    background: 'rgba(255,255,255,0.50)',
    border: '1px solid rgba(255,255,255,0.60)',
  } as React.CSSProperties,
}

const QUICK_AMOUNTS = ['1', '5', '10', '20', '50']

type Tab = 'home' | 'pay' | 'receive' | 'history' | 'vault' | 'chit' | 'contacts'

interface HistoryEntry {
  hash: string
  to: string
  amount: string
  note: string
  ts: number
  dir: 'out' | 'in'
}

interface Favourite {
  address: string
  name: string
}

interface Contact {
  address: string
  name: string
  emoji?: string
}

// ── Bridge helpers ─────────────────────────────────────────────────────────────
const appKit = new AppKit()

interface BridgeChain { label: string; chain: Chain; kitName: string }
const BRIDGE_CHAINS: BridgeChain[] = [
  { label: 'Base', chain: base, kitName: 'Base' },
  { label: 'Arbitrum', chain: arbitrum, kitName: 'Arbitrum' },
  { label: 'Optimism', chain: optimism, kitName: 'OP Mainnet' },
  { label: 'Polygon', chain: polygon, kitName: 'Polygon' },
]

function withAddChainFallback(provider: EIP1193Provider, chains: Chain[]): EIP1193Provider {
  const send = provider.request.bind(provider) as (args: { method: string; params?: unknown }) => Promise<unknown>
  const request = (async (args: { method: string; params?: unknown }) => {
    try { return await send(args) }
    catch (error) {
      const e = error as { code?: number }
      if (args.method !== 'wallet_switchEthereumChain' || e?.code !== 4902) throw error
      const [{ chainId }] = args.params as [{ chainId: string }]
      const ch = chains.find(c => c.id === Number(chainId))
      if (!ch) throw error
      await send({ method: 'wallet_addEthereumChain', params: [{ chainId, chainName: ch.name, nativeCurrency: ch.nativeCurrency, rpcUrls: [...ch.rpcUrls.default.http] }] })
      return send(args)
    }
  }) as EIP1193Provider['request']
  return new Proxy(provider, {
    get(t, p): unknown {
      if (p === 'request') return request
      const value: unknown = Reflect.get(t, p, t)
      return typeof value === 'function' ? (value).bind(t) : value
    },
  })
}

// ── INR rate (CoinGecko). Returns null when the rate cannot be fetched ───────────
async function fetchInrRate(): Promise<number | null> {
  try {
    const res = await fetch(
      'https://api.coingecko.com/api/v3/simple/price?ids=usd-coin&vs_currencies=inr',
      { signal: AbortSignal.timeout(5000) },
    )
    if (!res.ok) return null
    const json = await res.json() as { 'usd-coin'?: { inr?: number } }
    const r = json['usd-coin']?.inr
    return typeof r === 'number' && r > 0 ? r : null
  } catch { return null }
}
const QUOTE_MS = 60_000          // how long a rupee quote stays locked
const RATE_MOVE_LIMIT = 0.005    // re-quote if the rate moved more than 0.5% before sending

// ── Local storage helpers ──────────────────────────────────────────────────────
function loadHistory(): HistoryEntry[] {
  try { return JSON.parse(localStorage.getItem('bachat_history') ?? '[]') as HistoryEntry[] } catch { return [] }
}
function loadFavourites(): Favourite[] {
  try { return JSON.parse(localStorage.getItem('bachat_favs') ?? '[]') as Favourite[] } catch { return [] }
}
function loadContacts(): Contact[] {
  try { return JSON.parse(localStorage.getItem('bachat_contacts') ?? '[]') as Contact[] } catch { return [] }
}
function resolveLabel(addr: string, contacts: Contact[], favs: Favourite[]): string {
  const c = contacts.find(x => x.address.toLowerCase() === addr.toLowerCase())
  if (c) return (c.emoji ? c.emoji + ' ' : '') + c.name
  const f = favs.find(x => x.address.toLowerCase() === addr.toLowerCase())
  if (f) return f.name
  return shortAddr(addr)
}

function shortAddr(addr: string) {
  return addr.slice(0, 6) + '…' + addr.slice(-4)
}
function fmtDate(ts: number) {
  return new Date(ts).toLocaleString([], { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })
}

// ── Switch between the new contracts and the older ones ─────────────────────────
function VersionToggle({ value, onChange, dark }: { value: 'new' | 'old'; onChange: (v: 'new' | 'old') => void; dark: boolean }) {
  const base = 'flex-1 py-2 text-xs font-bold rounded-lg transition'
  const on = { background: dark ? 'rgba(255,255,255,0.14)' : 'white', color: dark ? '#e8eefc' : '#1d4ed8', boxShadow: '0 1px 4px rgba(0,0,0,0.12)' }
  const off = { background: 'transparent', color: dark ? '#9fb0d0' : '#6b7c99' }
  return (
    <div className="flex gap-1 p-1 rounded-xl mb-3" style={{ background: dark ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.05)' }}>
      <button className={base} style={value === 'new' ? on : off} onClick={() => onChange('new')}>New</button>
      <button className={base} style={value === 'old' ? on : off} onClick={() => onChange('old')}>Older (first version)</button>
    </div>
  )
}

// ── Per-tab "how it works" intro ───────────────────────────────────────────────
const TAB_INTROS: Record<string, { title: string; points: string[]; note?: string }> = {
  pay: {
    title: 'Send USDC in seconds',
    points: [
      'Enter a wallet address, or scan the QR code of a shop or friend.',
      'Type the amount in rupees or in USDC. The other one is shown live.',
      'The small network fee is paid in USDC and shown before you send.',
    ],
  },
  receive: {
    title: 'Get paid with your own QR',
    points: [
      'Add your shop or personal name, and an amount if you want one.',
      'Show the QR on your phone, share the link, or print it for your counter.',
      'Customers scan it and pay you in USDC straight to your wallet.',
    ],
  },
  vault: {
    title: 'Save toward a goal',
    points: [
      'Create a vault with a goal name, a target amount and an unlock date.',
      'Deposit USDC whenever you can.',
      'Reach both the target and the date and you withdraw everything with no fee.',
      'Withdraw earlier and a 2% fee applies. The Vault does not pay interest.',
    ],
  },
  chit: {
    title: 'Save together in a committee',
    points: [
      'Start a committee with 2 to 20 members and an amount to pay each round.',
      'Every round, each member pays in. When all have paid, the pot goes to that round\'s member, in the order members were added.',
      'Everyone receives the pot once. Tap Claim to move your pot to your wallet.',
    ],
    note: 'Only add people you trust. A member who has already received the pot can stop paying, and there is no collateral.',
  },
  history: {
    title: 'Your activity',
    points: [
      'Payments, vault deposits and committee payments are read live from Arc.',
      'Tap any row to open the transaction on the explorer.',
    ],
  },
  contacts: {
    title: 'Name your wallets',
    points: [
      'Save a name for a wallet address so you see names instead of 0x codes.',
      'Contacts are stored on this device only. Clearing browser data removes them.',
    ],
  },
}

function TabIntro({ id, dk, cardStyle, textMain, textMuted }: {
  id: string; dk: boolean; cardStyle: React.CSSProperties; textMain: string; textMuted: string
}) {
  const intro = TAB_INTROS[id]
  const key = `bachat_intro_${id}`
  const read = () => { try { return localStorage.getItem(key) !== '1' } catch { return true } }
  const [open, setOpen] = useState(read)
  if (!intro) return null
  const close = () => { try { localStorage.setItem(key, '1') } catch { /* ignore */ } setOpen(false) }
  const reopen = () => { try { localStorage.removeItem(key) } catch { /* ignore */ } setOpen(true) }

  if (!open) {
    return (
      <button onClick={reopen} className="flex items-center gap-1 text-xs font-semibold" style={{ color: textMuted }}>
        <Info size={13} /> How it works
      </button>
    )
  }
  return (
    <div className="rounded-2xl p-4 bp-card-in" style={{ ...cardStyle, border: '1px solid rgba(99,102,241,0.25)' }}>
      <div className="flex items-start justify-between gap-2 mb-2">
        <div className="flex items-center gap-2">
          <div className="flex size-7 items-center justify-center rounded-full" style={{ background: dk ? 'rgba(99,102,241,0.2)' : 'rgba(99,102,241,0.12)', color: '#6366f1' }}>
            <Info size={14} />
          </div>
          <p className="text-sm font-bold" style={{ color: textMain, fontFamily: 'Space Grotesk,sans-serif' }}>{intro.title}</p>
        </div>
        <button onClick={close} aria-label="Dismiss" className="flex size-6 items-center justify-center rounded-full" style={{ color: textMuted }}>
          <X size={14} />
        </button>
      </div>
      <ul className="space-y-1.5 pl-1">
        {intro.points.map((p, i) => (
          <li key={i} className="flex gap-2 text-xs leading-relaxed" style={{ color: textMuted }}>
            <span style={{ color: '#6366f1', fontWeight: 700 }}>{i + 1}.</span>
            <span>{p}</span>
          </li>
        ))}
      </ul>
      {intro.note && (
        <p className="mt-2.5 rounded-xl px-3 py-2 text-xs font-medium" style={{ background: 'rgba(245,158,11,0.12)', color: dk ? '#fbbf24' : '#92400e' }}>
          {intro.note}
        </p>
      )}
    </div>
  )
}

// ── Open BachatPay inside a wallet app's own browser (most reliable on phones) ─
function OpenInWallet({ dk, textMain, textMuted }: { dk: boolean; textMain: string; textMuted: string }) {
  const isMobile = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent)
  const hasInjected = !!(window as unknown as { ethereum?: unknown }).ethereum
  // Already inside a wallet browser, or on desktop: nothing to show
  if (!isMobile || hasInjected) return null

  const enc = encodeURIComponent(window.location.origin)
  const links = [
    { name: 'MetaMask', emoji: '🦊', href: `https://link.metamask.io/dapp/${window.location.host}` },
    { name: 'Trust Wallet', emoji: '🛡️', href: `https://link.trustwallet.com/open_url?url=${enc}` },
    { name: 'Coinbase Wallet', emoji: '🔵', href: `https://go.cb-w.com/dapp?cb_url=${enc}` },
  ]

  return (
    <div className="mb-3 rounded-xl p-3 text-left" style={{ background: dk ? 'rgba(255,255,255,0.06)' : 'rgba(59,130,246,0.06)', border: `1px solid ${dk ? 'rgba(255,255,255,0.1)' : 'rgba(59,130,246,0.15)'}` }}>
      <p className="text-xs font-bold mb-0.5" style={{ color: textMain }}>Wallet not opening? Open BachatPay inside your wallet app</p>
      <p className="text-xs mb-2" style={{ color: textMuted }}>Tap your wallet. The app opens BachatPay in its own browser, then tap Connect Wallet there.</p>
      <div className="grid grid-cols-3 gap-2">
        {links.map(l => (
          <a key={l.name} href={l.href} rel="noopener noreferrer"
            className="flex flex-col items-center gap-1 rounded-lg py-2 text-center"
            style={{ background: dk ? 'rgba(255,255,255,0.08)' : 'white', border: `1px solid ${dk ? 'rgba(255,255,255,0.1)' : 'rgba(0,0,0,0.08)'}` }}>
            <span className="text-lg leading-none">{l.emoji}</span>
            <span className="text-xs font-semibold" style={{ color: textMain }}>{l.name}</span>
          </a>
        ))}
      </div>
    </div>
  )
}

// ── Root component — routes between landing and app ───────────────────────────
export default function App() {
  const wagmiConfig = useConfig()

  // Safety net: if the wallet was not restored after a refresh (some extensions
  // announce themselves late), try once more. Respects an explicit disconnect.
  useEffect(() => {
    const t = setTimeout(() => {
      if (getAccount(wagmiConfig).status === 'disconnected') void reconnectWallet(wagmiConfig)
    }, 1500)
    return () => clearTimeout(t)
  }, [wagmiConfig])

  const [showLanding, setShowLanding] = useState(() => {
    // Payment links go straight to the pay screen
    if (new URLSearchParams(window.location.search).get('to')) return false
    // Installed phone app opens straight to the dashboard
    const standalone =
      window.matchMedia('(display-mode: standalone)').matches ||
      (navigator as Navigator & { standalone?: boolean }).standalone === true
    if (standalone) return false
    // Returning visitors skip the landing page
    try { return localStorage.getItem('bachat_entered') !== '1' } catch { return true }
  })
  const enterApp = () => {
    try { localStorage.setItem('bachat_entered', '1') } catch { /* ignore */ }
    setShowLanding(false)
  }
  if (showLanding) return <LandingPage onEnterApp={enterApp} />
  return <AppMain onGoBack={() => setShowLanding(true)} />
}

// ── Main app ───────────────────────────────────────────────────────────────────
function AppMain({ onGoBack }: { onGoBack: () => void }) {
  const { address, isConnected } = useAccount()
  const { setOpen: openWalletModal } = useModal()
  const { connect } = useConnect()
  const connectors = useConnectors()
  const [rabbyConnecting, setRabbyConnecting] = useState(false)

  const connectWithRabby = useCallback(async () => {
    setRabbyConnecting(true)
    try {
      const wc = connectors.find(c => c.id === 'walletConnect')
      if (wc) {
        type WcProvider = { signer?: { uri?: string }; on?: (ev: string, cb: (u: string) => void) => void }
        const provider = await (wc as unknown as { getProvider?: () => Promise<WcProvider> }).getProvider?.()
        let uri: string | null = null
        if (provider?.signer?.uri) {
          uri = provider.signer.uri
        } else if (provider?.on) {
          await new Promise<void>(resolve => {
            provider.on?.('display_uri', (u: string) => { uri = u; resolve() })
            connect({ connector: wc })
            setTimeout(resolve, 1200)
          })
        }
        if (uri) {
          const encoded = encodeURIComponent(uri)
          // Universal link works across both standalone PWA and mobile browsers
          window.location.href = `https://rabby.io/wc?uri=${encoded}`
        }
      }
      openWalletModal(true)
    } catch {
      openWalletModal(true)
    } finally {
      setRabbyConnecting(false)
    }
  }, [connectors, connect, openWalletModal])
  const chainId = useChainId()
  const { switchChainAsync } = useSwitchChain()
  const { data: connectorClient } = useConnectorClient()
  const [tab, setTab] = useState<Tab>(() => {
    const p = new URLSearchParams(window.location.search)
    return p.get('to') ? 'pay' : 'home'
  })

  // ── USDC balance ──────────────────────────────────────────────────────────
  const { data: usdcBalance, refetch: refetchBalance } = useReadContract({
    address: USDC_ADDRESS,
    abi: erc20Abi,
    functionName: 'balanceOf',
    args: address ? [address] : undefined,
    chainId: ARC_CHAIN_ID,
    query: { enabled: !!address },
  })
  const onArc = chainId === ARC_CHAIN_ID
  const balanceDisplay = usdcBalance != null
    ? parseFloat(formatUnits(usdcBalance, USDC_DECIMALS)).toFixed(2)
    : onArc ? '…' : '—'

  // ── Live INR rate (refreshes every 60s). rateAt = 0 means it never loaded ─────
  const [inrRate, setInrRate] = useState<number>(96) // placeholder only, never used until rateAt > 0
  const [rateAt, setRateAt] = useState(0)
  const [rateAge, setRateAge] = useState<string>('')
  useEffect(() => {
    let cancelled = false
    const load = async () => {
      const r = await fetchInrRate()
      if (cancelled || !r) return
      setInrRate(r)
      setRateAt(Date.now())
      setRateAge(new Date().toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit' }))
    }
    void load()
    const id = setInterval(() => void load(), 60_000)
    return () => { cancelled = true; clearInterval(id) }
  }, [])

  const toInr = (usdc: string | number) => {
    if (!rateAt) return '' // never show a made-up rupee value
    const n = typeof usdc === 'string' ? parseFloat(usdc) : usdc
    if (isNaN(n)) return ''
    return `₹${(n * inrRate).toFixed(2)}`
  }

  // ── History & Favourites ──────────────────────────────────────────────────
  const [history, setHistory] = useState<HistoryEntry[]>(loadHistory)
  const [favs, setFavs] = useState<Favourite[]>(loadFavourites)

  const saveEntry = useCallback((e: HistoryEntry) => {
    setHistory(prev => {
      const next = [e, ...prev].slice(0, 50)
      localStorage.setItem('bachat_history', JSON.stringify(next))
      return next
    })
  }, [])

  const toggleFav = useCallback((addr: string, name?: string) => {
    setFavs(prev => {
      const exists = prev.find(f => f.address.toLowerCase() === addr.toLowerCase())
      const next = exists
        ? prev.filter(f => f.address.toLowerCase() !== addr.toLowerCase())
        : [...prev, { address: addr, name: name ?? shortAddr(addr) }]
      localStorage.setItem('bachat_favs', JSON.stringify(next))
      return next
    })
  }, [])

  const isFav = (addr: string) => favs.some(f => f.address.toLowerCase() === addr.toLowerCase())

  // ── Dark mode ──────────────────────────────────────────────────────────────
  const [darkMode, setDarkMode] = useState(() => localStorage.getItem('bachat_dark') === '1')
  const toggleDark = () => setDarkMode(d => { localStorage.setItem('bachat_dark', d ? '0' : '1'); return !d })

  // ── Onboarding ────────────────────────────────────────────────────────────
  const [onboardStep, setOnboardStep] = useState<0|1|2|3>(() =>
    localStorage.getItem('bachat_onboarded') === '1' ? 0 : 1
  )
  const dismissOnboard = () => { localStorage.setItem('bachat_onboarded', '1'); setOnboardStep(0) }

  // ── Contacts book ─────────────────────────────────────────────────────────
  const [contacts, setContacts] = useState<Contact[]>(loadContacts)
  const [newContactAddr, setNewContactAddr] = useState('')
  const [newContactName, setNewContactName] = useState('')
  const [newContactEmoji, setNewContactEmoji] = useState('')

  const saveContact = useCallback((c: Contact) => {
    setContacts(prev => {
      const next = [c, ...prev.filter(x => x.address.toLowerCase() !== c.address.toLowerCase())]
      localStorage.setItem('bachat_contacts', JSON.stringify(next))
      return next
    })
  }, [])
  const deleteContact = useCallback((addr: string) => {
    setContacts(prev => {
      const next = prev.filter(x => x.address.toLowerCase() !== addr.toLowerCase())
      localStorage.setItem('bachat_contacts', JSON.stringify(next))
      return next
    })
  }, [])

  // ── Onchain history from Arc explorer ─────────────────────────────────────
  const [onchainHistory, setOnchainHistory] = useState<HistoryEntry[]>([])
  const [historyLoading, setHistoryLoading] = useState(false)
  const [historyRefreshKey, setHistoryRefreshKey] = useState(0)
  const refreshHistory = useCallback(() => setHistoryRefreshKey(k => k + 1), [])

  useEffect(() => {
    if (!address) return
    setHistoryLoading(true)
    const ctrl = new AbortController()
    const KNOWN: Record<string, string> = {
      [CONTRACTS.nanoPay.mainnet.toLowerCase()]: 'Payment',
      [CONTRACTS.bachatVault.mainnet.toLowerCase()]: 'Vault',
      [CONTRACTS.chitFund.mainnet.toLowerCase()]: 'Committee',
      [V2.bachatVault.toLowerCase()]: 'Vault',
      [V2.chitFund.toLowerCase()]: 'Committee',
    }
    void (async () => {
      try {
        // Fetch USDC token transfers
        const [transferRes, txRes] = await Promise.all([
          // The explorer rejects unknown query params (limit, _t), so send only supported ones
          fetch(`${ARC_EXPLORER_API}/addresses/${address}/token-transfers?token=${USDC_ADDRESS}`, { signal: ctrl.signal, cache: 'no-store' }),
          fetch(`${ARC_EXPLORER_API}/addresses/${address}/transactions`, { signal: ctrl.signal, cache: 'no-store' }),
        ])
        const seen = new Set<string>()
        const items: HistoryEntry[] = []

        if (transferRes.ok) {
          const data = await transferRes.json() as { items?: Array<{ transaction_hash: string; from: { hash: string }; to: { hash: string }; total: { value: string; decimals: string } | null; timestamp: string }> }
          // One transaction can hold several transfers (for example a vault payout plus a fee),
          // so add them up per transaction instead of keeping only the first one.
          const me = address.toLowerCase()
          const byTx = new Map<string, { net: number; ts: number; cp: string; cpSize: number; label?: string }>()
          for (const t of (data.items ?? [])) {
            if (!t.total) continue
            const amt = parseInt(t.total.value) / 10 ** parseInt(t.total.decimals)
            if (!Number.isFinite(amt)) continue
            const isOut = t.from.hash.toLowerCase() === me
            const isIn = t.to.hash.toLowerCase() === me
            if (!isOut && !isIn) continue
            const counterparty = isOut ? t.to.hash : t.from.hash
            const cur = byTx.get(t.transaction_hash) ?? { net: 0, ts: new Date(t.timestamp).getTime(), cp: counterparty, cpSize: -1 }
            cur.net += isOut ? -amt : amt
            if (amt > cur.cpSize) { cur.cp = counterparty; cur.cpSize = amt }
            cur.label = cur.label ?? KNOWN[counterparty.toLowerCase()]
            byTx.set(t.transaction_hash, cur)
          }
          for (const [hash, v] of byTx) {
            seen.add(hash)
            items.push({
              hash,
              to: v.cp,
              amount: Math.abs(v.net).toFixed(2),
              note: v.label ?? 'USDC transfer',
              ts: v.ts,
              dir: v.net < 0 ? 'out' : 'in',
            })
          }
        }

        // Also pull raw txs to catch contract interactions with no token transfer event
        if (txRes.ok) {
          const data2 = await txRes.json() as { items?: Array<{ hash: string; from: { hash: string }; to: { hash: string } | null; value: string; timestamp: string; status: string }> }
          for (const tx of (data2.items ?? [])) {
            if (seen.has(tx.hash) || tx.status !== 'ok' || !tx.to) continue
            const toAddr = tx.to.hash.toLowerCase()
            const label = KNOWN[toAddr]
            if (!label) continue // only show known contract interactions
            seen.add(tx.hash)
            items.push({
              hash: tx.hash,
              to: tx.to.hash,
              amount: '0.00',
              note: label,
              ts: new Date(tx.timestamp).getTime(),
              dir: 'out',
            })
          }
        }

        items.sort((a, b) => b.ts - a.ts)
        if (!ctrl.signal.aborted) setOnchainHistory(items.slice(0, 60))
      } catch { /* ignore */ }
      finally { if (!ctrl.signal.aborted) setHistoryLoading(false) }
    })()
    return () => ctrl.abort()
  }, [address, historyRefreshKey])

  // merged history: onchain first, then local-only entries not in onchain
  const mergedHistory = [
    ...onchainHistory,
    ...history.filter(h => !onchainHistory.find(o => o.hash === h.hash)),
  ].sort((a, b) => b.ts - a.ts).slice(0, 50)

  // ── Recent contacts (saved from pay history) ───────────────────────────────
  const saveRecentContact = useCallback((addr: string) => {
    try {
      const key = 'bachat_recents'
      const prev: string[] = JSON.parse(localStorage.getItem(key) ?? '[]') as string[]
      const next = [addr, ...prev.filter(a => a !== addr)].slice(0, 8)
      localStorage.setItem(key, JSON.stringify(next))
      setRecentAddrs(next)
    } catch { /* ignore */ }
  }, [])
  const [recentAddrs, setRecentAddrs] = useState<string[]>(() => {
    try { return JSON.parse(localStorage.getItem('bachat_recents') ?? '[]') as string[] } catch { return [] }
  })

  // ── Which version of Vault / Committee to show (new contracts by default) ──
  const [vaultVer, setVaultVer] = useState<'new' | 'old'>('new')
  const [chitVer, setChitVer] = useState<'new' | 'old'>('new')

  // ── Pay tab ───────────────────────────────────────────────────────────────
  const [payTo, setPayTo] = useState(() => new URLSearchParams(window.location.search).get('to') ?? '')
  const [payAmount, setPayAmount] = useState(() => new URLSearchParams(window.location.search).get('amount') ?? '')
  const [payNote, setPayNote] = useState(() => new URLSearchParams(window.location.search).get('note') ?? '')
  const [payStep, setPayStep] = useState<'idle' | 'sending' | 'done'>('idle')
  const [payHash, setPayHash] = useState<`0x${string}` | undefined>()
  const [payInrMode, setPayInrMode] = useState(true)
  const [payInrAmount, setPayInrAmount] = useState(() => new URLSearchParams(window.location.search).get('inr') ?? '')
  // Rate lock: the rupee rate is frozen for 60s while the payer reviews, then refreshed
  const [quote, setQuote] = useState<{ rate: number; at: number } | null>(null)
  const [quoteLeft, setQuoteLeft] = useState(0)
  const [quoteStale, setQuoteStale] = useState(false)
  const lastRefreshTry = useRef(0)

  useEffect(() => {
    if (!payInrMode || !payInrAmount) return
    const inr = parseFloat(payInrAmount)
    if (!(inr > 0)) return
    let busy = false
    const tick = async () => {
      if (busy) return
      const now = Date.now()
      if (!quote) {
        // First lock (for example when opened from a request link with a rupee amount)
        if (rateAt > 0) {
          setQuote({ rate: inrRate, at: now })
          setQuoteLeft(QUOTE_MS / 1000)
          setPayAmount((inr / inrRate).toFixed(4))
        }
        return
      }
      const left = Math.max(0, Math.ceil((quote.at + QUOTE_MS - now) / 1000))
      setQuoteLeft(left)
      if (left > 0) return
      if (now - lastRefreshTry.current < 10_000) return
      lastRefreshTry.current = now
      busy = true
      const r = await fetchInrRate()
      busy = false
      if (!r) { setQuoteStale(true); return }
      setInrRate(r)
      setRateAt(Date.now())
      setQuote({ rate: r, at: Date.now() })
      setQuoteLeft(QUOTE_MS / 1000)
      setQuoteStale(false)
      setPayAmount((inr / r).toFixed(4))
      toast(`Rate updated: 1 USDC = ₹${r.toFixed(2)}`)
    }
    const id = setInterval(() => void tick(), 1000)
    return () => clearInterval(id)
  }, [payInrMode, payInrAmount, quote, inrRate, rateAt])

  // ── Gas estimate ───────────────────────────────────────────────────────────
  const [gasEst, setGasEst] = useState<string>('')
  useEffect(() => {
    if (!isAddress(payTo) || !payAmount || !address) { setGasEst(''); return }
    const ctrl = new AbortController()
    void (async () => {
      try {
        const res = await fetch('https://rpc.mainnet.arc.io', {
          method: 'POST', signal: ctrl.signal,
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ jsonrpc:'2.0', id:1, method:'eth_gasPrice', params:[] }),
        })
        const j = await res.json() as { result: string }
        const gasPriceWei = parseInt(j.result, 16)
        const gasUnits = 65000
        const gasCostUSDC = (gasPriceWei * gasUnits) / 1e18
        const display = gasCostUSDC < 0.001 ? '<$0.001' : `~$${gasCostUSDC.toFixed(4)}`
        if (!ctrl.signal.aborted) setGasEst(display)
      } catch { if (!ctrl.signal.aborted) setGasEst('') }
    })()
    return () => ctrl.abort()
  }, [payTo, payAmount, address])

  const { writeContractAsync: transferUsdc } = useWriteContract()
  const { isSuccess: transferSuccess } = useWaitForTransactionReceipt({ hash: payHash, chainId: ARC_CHAIN_ID })

  useEffect(() => {
    if (!transferSuccess || payStep !== 'sending' || !payHash) return
    setPayStep('done')
    saveEntry({ hash: payHash, to: payTo, amount: payAmount, note: payNote, ts: Date.now(), dir: 'out' })
    saveRecentContact(payTo)
    void refetchBalance()
    // Refresh history after a short delay so explorer indexes the tx
    setTimeout(refreshHistory, 4000)
    toast.success('Payment sent!')
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [transferSuccess])

  const handlePay = useCallback(async () => {
    if (!address || !isAddress(payTo) || !payAmount) return
    if (chainId !== ARC_CHAIN_ID) { await switchChainAsync({ chainId: ARC_CHAIN_ID }); return }
    if (payInrMode && payInrAmount) {
      // Re-check the live rate right before sending so the merchant gets the right rupee value
      setPayStep('sending')
      const inr = parseFloat(payInrAmount)
      const locked = quote?.rate ?? inrRate
      const fresh = await fetchInrRate()
      if (!fresh) {
        toast.error('Could not confirm the rupee rate. Try again, or switch to USDC.')
        setPayStep('idle')
        return
      }
      if (Math.abs(fresh - locked) / locked > RATE_MOVE_LIMIT) {
        setInrRate(fresh)
        setRateAt(Date.now())
        setQuote({ rate: fresh, at: Date.now() })
        setQuoteLeft(QUOTE_MS / 1000)
        setQuoteStale(false)
        setPayAmount((inr / fresh).toFixed(4))
        toast(`The rate moved to ₹${fresh.toFixed(2)} per USDC. Check the new amount and tap Pay again.`)
        setPayStep('idle')
        return
      }
    }
    try {
      setPayStep('sending')
      const hash = await transferUsdc({
        address: USDC_ADDRESS,
        abi: erc20Abi,
        functionName: 'transfer',
        args: [payTo, parseUnits(payAmount, USDC_DECIMALS)],
        chainId: ARC_CHAIN_ID,
      })
      setPayHash(hash)
    } catch (e) {
      toast.error((e as Error).message?.slice(0, 80) ?? 'Payment failed')
      setPayStep('idle')
    }
  }, [address, payTo, payAmount, chainId, switchChainAsync, transferUsdc, payInrMode, payInrAmount, quote, inrRate])

  const resetPay = () => { setPayStep('idle'); setPayTo(''); setPayAmount(''); setPayNote(''); setPayHash(undefined); setPayInrAmount(''); setQuote(null); setQuoteStale(false) }

  // ── QR Scanner ────────────────────────────────────────────────────────────
  const [scanning, setScanning] = useState(false)
  const scannerRef = useRef<Html5Qrcode | null>(null)
  const scanDivId = 'qr-reader'

  const startScan = useCallback(async () => {
    setScanning(true)
    setTab('pay')
    await new Promise(r => setTimeout(r, 120))
    const scanner = new Html5Qrcode(scanDivId)
    scannerRef.current = scanner
    try {
      await scanner.start(
        { facingMode: 'environment' },
        { fps: 10, qrbox: { width: 240, height: 240 } },
        (text) => {
          stopScan()
          try {
            const url = new URL(text)
            const to = url.searchParams.get('to')
            const amt = url.searchParams.get('amount')
            const inr = url.searchParams.get('inr')
            const note = url.searchParams.get('note')
            if (to && isAddress(to)) setPayTo(to)
            if (inr) { setPayInrMode(true); setPayInrAmount(inr); setPayAmount(''); setQuote(null) }
            else if (amt) { setPayInrAmount(''); setQuote(null); setPayAmount(amt) }
            if (note) setPayNote(note)
          } catch {
            if (isAddress(text)) setPayTo(text)
          }
          toast.success('QR scanned!')
        },
        () => { /* quiet scan errors */ },
      )
    } catch {
      stopScan()
      toast.error('Camera not available')
    }
  }, [])

  const stopScan = useCallback(() => {
    const s = scannerRef.current
    if (s) void (async () => { try { await s.stop() } catch { /* ignore */ } })()
    scannerRef.current = null
    setScanning(false)
  }, [])

  // Stop scanner when wallet connects (QR overlay would otherwise persist)
  useEffect(() => {
    if (isConnected && scanning) stopScan()
  }, [isConnected, scanning, stopScan])

  // ── Receive / QR tab ──────────────────────────────────────────────────────
  const [receiveAmount, setReceiveAmount] = useState('')
  const [receiveInrMode, setReceiveInrMode] = useState(true)
  const [receiveInr, setReceiveInr] = useState('')
  const [shareLink, setShareLink] = useState('')
  const [shopName, setShopName] = useState(() => localStorage.getItem('bachat_shopName') ?? '')
  const qrCardRef = useRef<HTMLDivElement>(null)

  const handleDownloadQR = useCallback(() => {
    const card = qrCardRef.current
    if (!card) return
    const svg = card.querySelector('svg')
    if (!svg) return
    const svgData = new XMLSerializer().serializeToString(svg)
    const W = 300, pad = 28
    const nameH = shopName ? 56 : 0
    const amtH = (receiveInrMode ? receiveInr : receiveAmount) ? 32 : 0
    const qSize = W - pad * 2
    const H = pad + nameH + qSize + 32 + amtH + pad
    const canvas = document.createElement('canvas')
    canvas.width = W * 2; canvas.height = H * 2
    const ctx = canvas.getContext('2d')
    if (!ctx) return
    ctx.scale(2, 2)
    // Background gradient
    const grad = ctx.createLinearGradient(0, 0, W, H)
    grad.addColorStop(0, '#1e3a8a'); grad.addColorStop(1, '#4c1d95')
    ctx.fillStyle = grad
    ctx.beginPath(); ctx.roundRect(0, 0, W, H, 18); ctx.fill()
    // Shop name
    let y = pad
    if (shopName) {
      ctx.textAlign = 'center'
      ctx.font = `800 ${shopName.length > 18 ? 17 : 21}px Arial, sans-serif`
      ctx.fillStyle = '#93c5fd'
      ctx.fillText(shopName, W / 2, y + 30)
      y += nameH
    }
    // White QR background
    ctx.fillStyle = 'white'
    ctx.beginPath(); ctx.roundRect(pad, y, qSize, qSize, 12); ctx.fill()
    // Draw QR SVG
    const img = new Image()
    const blob = new Blob([svgData], { type: 'image/svg+xml;charset=utf-8' })
    const url = URL.createObjectURL(blob)
    img.onload = () => {
      ctx.drawImage(img, pad + 8, y + 8, qSize - 16, qSize - 16)
      URL.revokeObjectURL(url)
      y += qSize
      // Footer
      ctx.font = '500 11px Arial, sans-serif'
      ctx.fillStyle = 'rgba(255,255,255,0.65)'
      ctx.fillText('Scan to pay USDC on Arc · BachatPay', W / 2, y + 20)
      y += 32
      // Amount
      if (receiveInrMode && receiveInr) {
        ctx.font = '700 14px Arial, sans-serif'
        ctx.fillStyle = 'white'
        ctx.fillText(`Pay ₹${receiveInr} in USDC`, W / 2, y + 16)
      } else if (!receiveInrMode && receiveAmount) {
        ctx.font = '700 14px Arial, sans-serif'
        ctx.fillStyle = 'white'
        ctx.fillText(`₹${(parseFloat(receiveAmount) * inrRate).toFixed(0)}  ·  $${receiveAmount} USDC`, W / 2, y + 16)
      }
      const a = document.createElement('a')
      a.download = `${shopName || 'bachatpay'}-payment-qr.png`
      a.href = canvas.toDataURL('image/png')
      a.click()
      toast.success('QR downloaded!')
    }
    img.src = url
  }, [shopName, receiveAmount, receiveInr, receiveInrMode, inrRate])

  const handlePrintQR = useCallback(() => {
    const card = qrCardRef.current
    if (!card) return
    const win = window.open('', '_blank')
    if (!win) return
    win.document.write(`<html><head><title>BachatPay QR — ${shopName || 'Payment'}</title><style>
      body{margin:0;display:flex;justify-content:center;align-items:center;min-height:100vh;background:#fff;font-family:'Space Grotesk',sans-serif;}
      .card{padding:32px;border-radius:20px;background:linear-gradient(135deg,#1e3a8a,#1e1b4b);text-align:center;display:inline-block;}
      .name{font-size:24px;font-weight:800;color:#93c5fd;margin-bottom:12px;}
      .qr-wrap{background:white;border-radius:16px;padding:12px;display:inline-block;}
      .footer{color:rgba(255,255,255,0.7);font-size:12px;margin-top:10px;}
      @media print{body{background:#fff;}@page{margin:1cm;}}
    </style></head><body><div class="card">
      ${shopName ? `<div class="name">${shopName}</div>` : ''}
      <div class="qr-wrap">${card.querySelector('svg')?.outerHTML ?? ''}</div>
      <div class="footer">Scan to pay USDC on Arc · BachatPay</div>
    </div></body></html>`)
    win.document.close()
    win.focus()
    setTimeout(() => { win.print() }, 500)
  }, [shopName])

  useEffect(() => {
    if (!address) return
    // A rupee request carries the rupee amount, so the payer's app locks a fresh rate when paying
    const qs = receiveInrMode
      ? (receiveInr ? `&inr=${receiveInr}` : '')
      : (receiveAmount ? `&amount=${receiveAmount}` : '')
    void buildShareLink(`/?to=${address}${qs}`).then(setShareLink)
  }, [address, receiveAmount, receiveInr, receiveInrMode])

  const handleShare = useCallback(async () => {
    if (!shareLink) return
    if (navigator.share) {
      try { await navigator.share({ title: 'Pay me via BachatPay', text: `Send me USDC on Arc`, url: shareLink }) }
      catch { /* user cancelled */ }
    } else {
      await navigator.clipboard.writeText(shareLink)
      toast.success('Link copied!')
    }
  }, [shareLink])

  const handleWhatsApp = useCallback(() => {
    if (!shareLink) return
    const ask = receiveInrMode ? (receiveInr ? `₹${receiveInr}` : 'USDC') : (receiveAmount ? `$${receiveAmount} USDC` : 'USDC')
    const msg = encodeURIComponent(`Pay me ${ask} via BachatPay: ${shareLink}`)
    window.open(`https://wa.me/?text=${msg}`, '_blank')
  }, [shareLink, receiveAmount, receiveInr, receiveInrMode])

  // ── Split bill ────────────────────────────────────────────────────────────
  const [splitTotal, setSplitTotal] = useState('')
  const [splitPeople, setSplitPeople] = useState('2')
  const [splitLink, setSplitLink] = useState('')
  const [showSplit, setShowSplit] = useState(false)

  useEffect(() => {
    if (!address || !splitTotal || !splitPeople) return
    const per = (parseFloat(splitTotal) / parseInt(splitPeople)).toFixed(2)
    void buildShareLink(`/?to=${address}&amount=${per}&note=Split+bill`).then(setSplitLink)
  }, [address, splitTotal, splitPeople])

  // ── Bridge ────────────────────────────────────────────────────────────────
  const [showBridge, setShowBridge] = useState(false)
  const [bridgeFrom, setBridgeFrom] = useState(BRIDGE_CHAINS[0])
  const [bridgeAmount, setBridgeAmount] = useState('')
  const [bridgeStep, setBridgeStep] = useState<'idle' | 'bridging' | 'done'>('idle')

  const handleBridge = useCallback(async () => {
    if (!connectorClient || !bridgeAmount) return
    if (chainId !== bridgeFrom.chain.id) {
      await switchChainAsync({ chainId: bridgeFrom.chain.id })
    }
    try {
      setBridgeStep('bridging')
      const rawProvider = (connectorClient.transport as unknown as { provider?: EIP1193Provider }).provider
      if (!rawProvider) throw new Error('No provider')
      const adapter = await createViemAdapterFromProvider({
        provider: withAddChainFallback(rawProvider, [arc, ...BRIDGE_CHAINS.map(b => b.chain)]),
      })
      await appKit.bridge({
        token: 'USDC',
        from: { adapter, chain: bridgeFrom.kitName as Parameters<typeof appKit.bridge>[0]['from']['chain'] },
        to: { adapter, chain: 'Arc' as Parameters<typeof appKit.bridge>[0]['to']['chain'] },
        amount: bridgeAmount,
      })
      setBridgeStep('done')
      void refetchBalance()
      toast.success(`Bridged ${bridgeAmount} USDC to Arc!`)
    } catch (e) {
      toast.error((e as Error).message?.slice(0, 80) ?? 'Bridge failed')
      setBridgeStep('idle')
    }
  }, [connectorClient, bridgeAmount, bridgeFrom, chainId, switchChainAsync, refetchBalance])

  // ── Render ────────────────────────────────────────────────────────────────
  const recentContacts = [...new Map(
    history.filter(h => h.dir === 'out').map(h => [h.to, h])
  ).values()].slice(0, 5)

  // ── Spending summary (7-day) ──────────────────────────────────────────────
  const weekAgo = Date.now() - 7 * 24 * 3600_000
  const weekEntries = mergedHistory.filter(h => h.ts >= weekAgo)
  const weekSent = weekEntries.filter(h => h.dir === 'out').reduce((s, h) => s + parseFloat(h.amount), 0)
  const weekReceived = weekEntries.filter(h => h.dir === 'in').reduce((s, h) => s + parseFloat(h.amount), 0)
  const weekTxCount = weekEntries.length

  const dk = darkMode
  const bg = dk ? { background: 'linear-gradient(160deg,#0f1c35 0%,#1a0a2e 50%,#0d1a2e 100%)' } : { background: 'linear-gradient(160deg,#f0f7ff 0%,#fffdf7 50%,#f7f0ff 100%)' }
  const cardStyle = dk ? { background:'rgba(255,255,255,0.06)', backdropFilter:'blur(24px)', WebkitBackdropFilter:'blur(24px)', border:'1px solid rgba(255,255,255,0.10)', boxShadow:'0 8px 32px rgba(0,0,0,0.4)' } as React.CSSProperties : glass.card
  const innerStyle = dk ? { background:'rgba(255,255,255,0.08)', border:'1px solid rgba(255,255,255,0.12)' } as React.CSSProperties : glass.inner
  const textMain = dk ? '#e8f0ff' : '#0f1c35'
  const textMuted = dk ? '#8ba3c7' : '#6b7c99'

  return (
    <div className="relative min-h-dvh overflow-hidden" style={bg}>
      {/* blobs */}
      <div className="pointer-events-none fixed inset-0 overflow-hidden">
        <div style={{ position:'absolute', top:'5%', left:'10%', width:260, height:260, borderRadius:'50%', background: dk ? 'radial-gradient(circle,rgba(59,130,246,0.15) 0%,transparent 70%)' : 'radial-gradient(circle,rgba(100,170,255,0.18) 0%,transparent 70%)', filter:'blur(50px)' }} />
        <div style={{ position:'absolute', bottom:'12%', right:'5%', width:220, height:220, borderRadius:'50%', background: dk ? 'radial-gradient(circle,rgba(139,92,246,0.15) 0%,transparent 70%)' : 'radial-gradient(circle,rgba(200,160,255,0.16) 0%,transparent 70%)', filter:'blur(50px)' }} />
      </div>

      {/* ── HEADER ── */}
      <header className="relative z-10 flex items-center justify-between px-4 pt-4 pb-3" style={{
        background: dk ? 'rgba(10,14,28,0.92)' : 'rgba(255,255,255,0.92)',
        backdropFilter: 'blur(20px)',
        WebkitBackdropFilter: 'blur(20px)',
        borderBottom: dk ? '1px solid rgba(255,255,255,0.06)' : '1px solid rgba(0,0,0,0.05)',
      }}>
        <button onClick={onGoBack} className="flex items-center gap-2.5 active:opacity-70">
          <div className="flex size-9 items-center justify-center rounded-2xl" style={{ background:'linear-gradient(135deg,#3b82f6,#8b5cf6)', boxShadow:'0 4px 12px rgba(99,102,241,0.4)' }}>
            <TokenUSDC size={18} variant="branded" />
          </div>
          <div>
            <span className="block font-extrabold" style={{ fontFamily:'Space Grotesk,sans-serif', color:textMain, fontSize:17, letterSpacing:'-0.02em', lineHeight:1.1 }}>BachatPay</span>
            <span className="block text-xs font-medium" style={{ color: dk ? 'rgba(255,255,255,0.35)' : 'rgba(0,0,0,0.35)', lineHeight:1 }}>Arc Mainnet</span>
          </div>
        </button>
        <div className="flex items-center gap-2">
          <button onClick={toggleDark} className="flex size-9 items-center justify-center rounded-2xl text-base transition active:scale-90" style={{ background: dk ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.05)' }}>
            {dk ? '☀️' : '🌙'}
          </button>
          <ConnectKitButton />
        </div>
      </header>

      {/* ── CONTENT ── */}
      <main className="relative z-10 mx-auto max-w-md px-4 pb-28 pt-4 space-y-4">
        {tab !== 'home' && (
          <TabIntro key={tab} id={tab} dk={dk} cardStyle={cardStyle} textMain={textMain} textMuted={textMuted} />
        )}

        {/* HOME TAB */}
        {tab === 'home' && (
          <>
            {/* Wrong-chain banner */}
            {isConnected && !onArc && (
              <button
                onClick={() => void switchChainAsync({ chainId: ARC_CHAIN_ID })}
                className="flex w-full items-center justify-between rounded-xl px-4 py-3 text-sm font-semibold"
                style={{ background:'#fef3c7', color:'#92400e', border:'1px solid #fde68a' }}>
                <span>Switch to Arc mainnet to see balance and pay</span>
                <span className="text-xs underline">Switch now</span>
              </button>
            )}

            {/* Balance hero */}
            <div className="rounded-3xl overflow-hidden bp-card-in" style={{ position:'relative', boxShadow:'0 8px 40px rgba(29,78,216,0.25)' }}>
              {/* Mesh gradient background */}
              <div style={{ background:'linear-gradient(135deg,#0f172a 0%,#1e1b4b 40%,#312e81 70%,#1d4ed8 100%)', padding:'22px 20px 24px', position:'relative', overflow:'hidden' }}>
                {/* Animated blobs */}
                <div className="bp-blob" style={{ position:'absolute', top:'-30px', right:'-20px', width:'140px', height:'140px', borderRadius:'50%', background:'rgba(124,58,237,0.35)', filter:'blur(40px)' }} />
                <div className="bp-blob-2" style={{ position:'absolute', bottom:'-20px', left:'10px', width:'100px', height:'100px', borderRadius:'50%', background:'rgba(59,130,246,0.3)', filter:'blur(30px)' }} />
                <div className="bp-blob-3" style={{ position:'absolute', top:'10px', left:'40%', width:'80px', height:'80px', borderRadius:'50%', background:'rgba(16,185,129,0.2)', filter:'blur(25px)' }} />
                {/* Header row */}
                <div className="flex items-center justify-between mb-4" style={{ position:'relative' }}>
                  <div className="flex items-center gap-2">
                    <div style={{ background:'rgba(255,255,255,0.15)', borderRadius:'8px', padding:'4px' }}>
                      <TokenUSDC size={16} variant="branded" />
                    </div>
                    <span className="text-xs font-bold tracking-widest uppercase" style={{ color:'rgba(255,255,255,0.65)', letterSpacing:'0.12em' }}>USDC Balance</span>
                  </div>
                  {isConnected && onArc && (
                    <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-full" style={{ background:'rgba(255,255,255,0.12)', border:'1px solid rgba(255,255,255,0.2)' }}>
                      <div style={{ width:6, height:6, borderRadius:'50%', background:'#4ade80', boxShadow:'0 0 6px #4ade80' }} />
                      <span className="text-xs font-semibold" style={{ color:'rgba(255,255,255,0.9)' }}>Arc Live</span>
                    </div>
                  )}
                </div>
                {/* Big balance */}
                <div style={{ position:'relative' }}>
                  <span className="bp-balance tabular-nums" style={{ fontFamily:'Space Grotesk,sans-serif', color:'white', letterSpacing:'-0.04em', fontSize:'clamp(2.4rem,10vw,3.2rem)', fontWeight:800, lineHeight:1.05, display:'block' }}>
                    {!isConnected ? '——' : !onArc ? '——' : `$${balanceDisplay}`}
                  </span>
                  {isConnected && onArc && usdcBalance != null && (
                    <div className="flex items-center gap-2 mt-2">
                      <span className="text-lg font-semibold tabular-nums" style={{ color:'rgba(255,255,255,0.8)' }}>{toInr(balanceDisplay)}</span>
                      <span className="text-xs px-2 py-0.5 rounded-full" style={{ background:'rgba(255,255,255,0.1)', color:'rgba(255,255,255,0.55)' }}>
                        {rateAt ? `1 USDC = ₹${inrRate.toFixed(2)}${rateAge ? ` · ${rateAge}` : ''}` : 'Rate unavailable'}
                      </span>
                    </div>
                  )}
                  {!isConnected && (
                    <p className="text-sm mt-2 font-medium" style={{ color:'rgba(255,255,255,0.5)' }}>Connect wallet to see balance</p>
                  )}
                </div>
              </div>
              {/* Action row — glassmorphism */}
              <div className="grid grid-cols-4 gap-0" style={{ background: dk ? 'rgba(15,23,42,0.95)' : 'rgba(255,255,255,0.97)', borderTop:'1px solid rgba(255,255,255,0.08)' }}>
                {[
                  { icon: <Send size={20} />, label: 'Send', action: () => setTab('pay'), gradient:'linear-gradient(135deg,#3b82f6,#1d4ed8)' },
                  { icon: <QrCode size={20} />, label: 'Receive', action: () => setTab('receive'), gradient:'linear-gradient(135deg,#8b5cf6,#6d28d9)' },
                  { icon: <ScanLine size={20} />, label: 'Scan', action: () => void startScan(), gradient:'linear-gradient(135deg,#10b981,#059669)' },
                  { icon: <Zap size={20} />, label: 'Bridge', action: () => setShowBridge(true), gradient:'linear-gradient(135deg,#f59e0b,#d97706)' },
                ].map(({ icon, label, action, gradient }) => (
                  <button key={label} onClick={action} className="bp-action-btn flex flex-col items-center gap-2 py-4">
                    <div className="flex size-11 items-center justify-center rounded-2xl text-white shadow-sm" style={{ background: gradient, boxShadow:`0 4px 12px rgba(0,0,0,0.15)` }}>
                      {icon}
                    </div>
                    <span className="text-xs font-bold" style={{ color:textMain }}>{label}</span>
                  </button>
                ))}
              </div>
            </div>

            {/* Favourites */}
            {favs.length > 0 && (
              <div className="rounded-2xl p-4" style={cardStyle}>
                <p className="mb-3 text-xs font-semibold uppercase tracking-widest" style={{ color:textMuted }}>Favourites</p>
                <div className="flex gap-3 overflow-x-auto pb-1">
                  {favs.map(f => (
                    <button key={f.address} onClick={() => { setPayTo(f.address); setTab('pay') }}
                      className="flex flex-col items-center gap-1 min-w-[60px] transition active:scale-95">
                      <div className="flex size-12 items-center justify-center rounded-full text-white text-base font-bold"
                        style={{ background:'linear-gradient(135deg,#3b82f6,#8b5cf6)' }}>
                        {f.name.slice(0, 1).toUpperCase()}
                      </div>
                      <span className="text-xs font-medium" style={{ color:textMain }}>{f.name}</span>
                    </button>
                  ))}
                </div>
              </div>
            )}

            {/* Recent */}
            {recentContacts.length > 0 && (
              <div className="rounded-2xl p-4" style={cardStyle}>
                <p className="mb-3 text-xs font-semibold uppercase tracking-widest" style={{ color:textMuted }}>Recent</p>
                <div className="space-y-2">
                  {recentContacts.map(h => (
                    <button key={h.to} onClick={() => { setPayTo(h.to); setTab('pay') }}
                      className="flex w-full items-center gap-3 rounded-xl px-3 py-2.5 transition active:scale-95"
                      style={{ background: dk ? 'rgba(255,255,255,0.07)' : 'rgba(59,130,246,0.06)', border: `1px solid ${dk ? 'rgba(255,255,255,0.08)' : 'rgba(59,130,246,0.1)'}` }}>
                      <div className="flex size-10 items-center justify-center rounded-full text-white text-sm font-bold flex-shrink-0"
                        style={{ background:'linear-gradient(135deg,#10b981,#3b82f6)' }}>
                        {h.to.slice(2, 4).toUpperCase()}
                      </div>
                      <div className="flex-1 text-left">
                        <p className="text-sm font-semibold" style={{ color:textMain }}>{resolveLabel(h.to, contacts, favs)}</p>
                        <p className="text-xs" style={{ color:textMuted }}>${h.amount} USDC · {toInr(h.amount)} · {fmtDate(h.ts)}</p>
                      </div>
                      <ChevronRight size={14} style={{ color:textMuted }} />
                    </button>
                  ))}
                </div>
              </div>
            )}

            {/* Split bill shortcut */}
            <button onClick={() => setShowSplit(true)}
              className="flex w-full items-center gap-3 rounded-2xl p-4 transition active:scale-95"
              style={cardStyle}>
              <div className="flex size-10 items-center justify-center rounded-full" style={{ background:'rgba(16,185,129,0.12)', color:'#059669' }}>
                <Users size={20} />
              </div>
              <div className="flex-1 text-left">
                <p className="text-sm font-semibold" style={{ color:textMain }}>Split Bill</p>
                <p className="text-xs" style={{ color:textMuted }}>Divide a bill and share payment links</p>
              </div>
              <ChevronRight size={16} style={{ color:textMuted }} />
            </button>

            {/* Weekly spending summary */}
            {isConnected && weekTxCount > 0 && (
              <div className="rounded-2xl p-4" style={cardStyle}>
                <div className="flex items-center justify-between mb-3">
                  <p className="text-xs font-semibold uppercase tracking-widest" style={{ color:textMuted }}>This Week</p>
                  <span className="text-xs px-2 py-0.5 rounded-full font-semibold" style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>{weekTxCount} txn{weekTxCount !== 1 ? 's' : ''}</span>
                </div>
                <div className="grid grid-cols-2 gap-3">
                  <div className="rounded-xl p-3" style={{ background:'rgba(239,68,68,0.07)', border:'1px solid rgba(239,68,68,0.12)' }}>
                    <div className="flex items-center gap-1.5 mb-1">
                      <TrendingDown size={14} style={{ color:'#dc2626' }} />
                      <span className="text-xs font-semibold" style={{ color:'#dc2626' }}>Sent</span>
                    </div>
                    <p className="text-lg font-bold tabular-nums" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>${weekSent.toFixed(2)}</p>
                    <p className="text-xs mt-0.5" style={{ color:textMuted }}>{toInr(weekSent)}</p>
                  </div>
                  <div className="rounded-xl p-3" style={{ background:'rgba(16,185,129,0.07)', border:'1px solid rgba(16,185,129,0.12)' }}>
                    <div className="flex items-center gap-1.5 mb-1">
                      <TrendingUp size={14} style={{ color:'#059669' }} />
                      <span className="text-xs font-semibold" style={{ color:'#059669' }}>Received</span>
                    </div>
                    <p className="text-lg font-bold tabular-nums" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>${weekReceived.toFixed(2)}</p>
                    <p className="text-xs mt-0.5" style={{ color:textMuted }}>{toInr(weekReceived)}</p>
                  </div>
                </div>
                {weekSent > 0 && weekReceived > 0 && (
                  <div className="mt-3">
                    <div className="flex justify-between text-xs mb-1" style={{ color:textMuted }}>
                      <span>Net</span>
                      <span style={{ color: weekReceived >= weekSent ? '#059669' : '#dc2626', fontWeight:600 }}>
                        {weekReceived >= weekSent ? '+' : '-'}${Math.abs(weekReceived - weekSent).toFixed(2)}
                      </span>
                    </div>
                    <div className="rounded-full overflow-hidden h-1.5" style={{ background: dk ? 'rgba(255,255,255,0.1)' : '#e5e7eb' }}>
                      <div className="h-full rounded-full" style={{ width:`${Math.min(100, (weekSent / (weekSent + weekReceived)) * 100).toFixed(0)}%`, background:'linear-gradient(90deg,#dc2626,#f97316)' }} />
                    </div>
                  </div>
                )}
              </div>
            )}

            {!isConnected && (
              <div className="rounded-2xl p-5 text-center" style={cardStyle}>
                <Wallet size={32} className="mx-auto mb-3" style={{ color:'#3b82f6' }} />
                <p className="font-bold mb-1" style={{ color:textMain }}>Connect your wallet</p>
                <p className="text-sm mb-3" style={{ color:textMuted }}>Tap "Connect Wallet" above. Works with:</p>
                <div className="flex flex-wrap justify-center gap-2 mb-3">
                  {['🦊 MetaMask','🛡️ Trust','🌈 Rainbow','🔵 Coinbase','⭕ OKX','👻 Phantom'].map(w => (
                    <span key={w} className="text-xs font-semibold px-2 py-1 rounded-full" style={{ background: darkMode ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.06)', color:textMain }}>{w}</span>
                  ))}
                </div>
                <button
                  onClick={() => openWalletModal(true)}
                  className="w-full py-3 rounded-xl text-sm font-bold flex items-center justify-center gap-2 mb-2 shadow-lg"
                  style={{ background: 'linear-gradient(135deg,#2563eb,#3b82f6)', color: 'white' }}
                >
                  <Zap size={16} /> Connect Wallet (WalletConnect)
                </button>
                <OpenInWallet dk={dk} textMain={textMain} textMuted={textMuted} />
                <p className="text-xs text-center" style={{ color:textMuted }}>Supports MetaMask, Trust, Rainbow, Coinbase, Rabby & 400+ wallets</p>
              </div>
            )}
          </>
        )}

        {/* PAY TAB */}
        {tab === 'pay' && (
          <div className="rounded-2xl p-5" style={cardStyle}>
            {payStep === 'done' && payHash ? (
              <div className="text-center py-4">
                <CheckCircle2 size={48} className="mx-auto mb-3" style={{ color:'#10b981' }} />
                <p className="text-lg font-bold mb-1" style={{ color:textMain }}>Sent!</p>
                <p className="text-sm mb-4" style={{ color:textMuted }}>${payAmount} USDC {payAmount ? `(${toInr(payAmount)})` : ''} to {resolveLabel(payTo, contacts, favs)}</p>
                <div className="flex gap-2 justify-center">
                  <a href={`${EXPLORER}/tx/${payHash}`} target="_blank" rel="noopener noreferrer"
                    className="flex items-center gap-1 rounded-xl px-4 py-2.5 text-sm font-semibold"
                    style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                    <ExternalLink size={14} /> Explorer
                  </a>
                  <button onClick={resetPay}
                    className="rounded-xl px-4 py-2.5 text-sm font-semibold text-white"
                    style={{ background:'#1d4ed8' }}>
                    Send Again
                  </button>
                </div>
              </div>
            ) : (
              <>
                <div className="flex items-center justify-between mb-4">
                  <h2 className="font-bold text-base" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Send USDC</h2>
                  <button onClick={() => void startScan()} className="flex items-center gap-1 rounded-xl px-3 py-1.5 text-xs font-semibold"
                    style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                    <ScanLine size={14} /> Scan QR
                  </button>
                </div>

                {/* QR scanner viewport */}
                {scanning && (
                  <div className="relative mb-4 rounded-xl overflow-hidden" style={{ height: 260 }}>
                    <div id={scanDivId} className="w-full h-full" />
                    <button onClick={stopScan}
                      className="absolute top-2 right-2 flex size-8 items-center justify-center rounded-full"
                      style={{ background:'rgba(0,0,0,0.5)', color:'white' }}>
                      <X size={14} />
                    </button>
                  </div>
                )}

                {/* To address */}
                <div className="mb-3" style={innerStyle}>
                  <div className="rounded-xl p-3">
                    <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>To</label>
                    <input
                      value={payTo}
                      onChange={e => setPayTo(e.target.value)}
                      placeholder="0x wallet address"
                      className="w-full bg-transparent text-sm outline-none font-mono"
                      style={{ color:textMain }}
                    />
                  </div>
                </div>

                {/* Favourites + recents quick-select */}
                {!payTo && (favs.length > 0 || recentAddrs.length > 0) && (
                  <div className="mb-3">
                    {favs.length > 0 && (
                      <>
                        <p className="text-xs font-semibold mb-1.5" style={{ color:textMuted }}>Favourites</p>
                        <div className="flex gap-2 overflow-x-auto pb-1 mb-2">
                          {favs.map(f => (
                            <button key={f.address} onClick={() => setPayTo(f.address)}
                              className="flex-shrink-0 flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold"
                              style={{ background:'rgba(245,158,11,0.12)', color:'#b45309' }}>
                              ⭐ {f.name}
                            </button>
                          ))}
                        </div>
                      </>
                    )}
                    {recentAddrs.filter(a => !favs.find(f => f.address === a)).length > 0 && (
                      <>
                        <p className="text-xs font-semibold mb-1.5" style={{ color:textMuted }}>Recent</p>
                        <div className="flex gap-2 overflow-x-auto pb-1">
                          {recentAddrs.filter(a => !favs.find(f => f.address === a)).slice(0, 5).map(a => (
                            <button key={a} onClick={() => setPayTo(a)}
                              className="flex-shrink-0 rounded-full px-3 py-1.5 text-xs font-semibold"
                              style={{ background:'rgba(59,130,246,0.10)', color:'#1d4ed8' }}>
                              {resolveLabel(a, contacts, favs)}
                            </button>
                          ))}
                        </div>
                      </>
                    )}
                  </div>
                )}

                {/* Amount with INR toggle */}
                <div className="mb-3" style={innerStyle}>
                  <div className="rounded-xl p-3">
                    <div className="flex items-center justify-between mb-2">
                      <label className="text-sm font-bold" style={{ color:textMain }}>{payInrMode ? '₹ Enter amount in Rupees' : '$ Enter amount in USDC'}</label>
                      <button onClick={() => { setPayInrMode(m => !m); setPayInrAmount(''); setPayAmount(''); setQuote(null); setQuoteStale(false) }}
                        className="flex items-center gap-1 text-xs font-bold px-3 py-1.5 rounded-full"
                        style={{ background: payInrMode ? 'rgba(59,130,246,0.15)' : 'rgba(34,197,94,0.15)', color: payInrMode ? '#1d4ed8' : '#16a34a', border: payInrMode ? '1px solid rgba(59,130,246,0.3)' : '1px solid rgba(34,197,94,0.3)' }}>
                        {payInrMode ? '$ Switch to USDC' : '₹ Switch to INR'}
                      </button>
                    </div>
                    {payInrMode ? (
                      <>
                        <div className="flex items-center gap-2">
                          <span className="text-2xl font-bold" style={{ color: textMuted }}>₹</span>
                          <input
                            value={payInrAmount}
                            onChange={e => {
                              const v = e.target.value
                              setPayInrAmount(v)
                              if (!v) { setQuote(null); setQuoteStale(false); setPayAmount(''); return }
                              const q = quote ?? (rateAt > 0 ? { rate: inrRate, at: Date.now() } : null)
                              if (q && !quote) { setQuote(q); setQuoteLeft(QUOTE_MS / 1000) }
                              const n = parseFloat(v)
                              setPayAmount(q && n > 0 ? (n / q.rate).toFixed(4) : '')
                            }}
                            placeholder="25"
                            type="number"
                            inputMode="decimal"
                            className="bp-input flex-1 bg-transparent text-3xl font-bold outline-none tabular-nums"
                            style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}
                          />
                        </div>
                        <div className="flex items-center justify-between mt-1">
                          {payAmount && parseFloat(payAmount) > 0
                            ? <p className="text-sm font-semibold" style={{ color:'#1d4ed8' }}>= ${parseFloat(payAmount).toFixed(4)} USDC</p>
                            : <p className="text-xs" style={{ color:textMuted }}>Enter ₹ amount above</p>
                          }
                          {!rateAt
                            ? <p className="text-xs font-semibold" style={{ color:'#b45309' }}>Live rate unavailable</p>
                            : quote
                              ? <p className="text-xs" style={{ color: quoteStale ? '#b45309' : textMuted }}>{quoteStale ? 'Rate expired, refreshing…' : `Rate locked ₹${quote.rate.toFixed(2)} · ${quoteLeft}s`}</p>
                              : <p className="text-xs" style={{ color:textMuted }}>1 USDC = ₹{inrRate.toFixed(2)}</p>}
                        </div>
                      </>
                    ) : (
                      <>
                        <input
                          value={payAmount}
                          onChange={e => setPayAmount(e.target.value)}
                          placeholder="0.00"
                          type="number"
                          inputMode="decimal"
                          className="bp-input w-full bg-transparent text-2xl font-bold outline-none tabular-nums"
                          style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}
                        />
                        {payAmount && parseFloat(payAmount) > 0 && (
                          <p className="text-xs mt-1" style={{ color:textMuted }}>{toInr(payAmount)}</p>
                        )}
                      </>
                    )}
                  </div>
                </div>

                {/* Quick chips */}
                <div className="flex gap-2 mb-3 flex-wrap">
                  {QUICK_AMOUNTS.map(a => (
                    <button key={a} onClick={() => { setPayInrMode(false); setPayInrAmount(''); setQuote(null); setQuoteStale(false); setPayAmount(a) }}
                      className="rounded-full px-3 py-1.5 text-xs font-semibold transition active:scale-95"
                      style={payAmount === a
                        ? { background:'#1d4ed8', color:'white' }
                        : { background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                      ${a}
                    </button>
                  ))}
                </div>

                {/* Note */}
                <div className="mb-4" style={innerStyle}>
                  <div className="rounded-xl p-3">
                    <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Note (optional)</label>
                    <input
                      value={payNote}
                      onChange={e => setPayNote(e.target.value)}
                      placeholder="Groceries, chai, rent…"
                      className="w-full bg-transparent text-sm outline-none"
                      style={{ color:textMain }}
                    />
                  </div>
                </div>

                {/* Fav toggle */}
                {isAddress(payTo) && (
                  <button onClick={() => toggleFav(payTo)}
                    className="flex items-center gap-1.5 mb-4 text-xs font-semibold"
                    style={{ color: isFav(payTo) ? '#f59e0b' : '#6b7c99' }}>
                    {isFav(payTo) ? <Star size={14} /> : <StarOff size={14} />}
                    {isFav(payTo) ? 'Saved to favourites' : 'Save to favourites'}
                  </button>
                )}

                {/* Wrong-chain warning on Pay tab */}
                {isConnected && !onArc && (
                  <button
                    onClick={() => void switchChainAsync({ chainId: ARC_CHAIN_ID })}
                    className="flex w-full items-center justify-between rounded-xl px-4 py-3 mb-3 text-sm font-semibold"
                    style={{ background:'#fef3c7', color:'#92400e', border:'1px solid #fde68a' }}>
                    <span>You're on the wrong network</span>
                    <span className="text-xs underline">Switch to Arc</span>
                  </button>
                )}

                {/* Gas estimate */}
                {gasEst && isAddress(payTo) && payAmount && (
                  <div className="flex items-center gap-1.5 mb-3 px-1">
                    <Zap size={12} style={{ color:'#10b981' }} />
                    <span className="text-xs" style={{ color:textMuted }}>Network fee: <span style={{ color:'#10b981', fontWeight:600 }}>{gasEst}</span> · Near-instant on Arc</span>
                  </div>
                )}

                {/* Pay button */}
                <button
                  onClick={() => void handlePay()}
                  disabled={!isConnected || !onArc || !isAddress(payTo) || !payAmount || payStep === 'sending' || (payInrMode && !!payInrAmount && (!rateAt || quoteStale))}
                  className="bp-pay-btn flex w-full items-center justify-center gap-2 rounded-2xl py-4 text-base font-bold text-white disabled:opacity-50"
                  style={{ minHeight:56 }}>
                  {payStep === 'sending'
                    ? <><Loader2 size={18} className="animate-spin" /> Sending…</>
                    : <><Send size={18} /> Pay {payAmount ? `$${payAmount}` : ''} USDC</>}
                </button>
                {payInrMode && payInrAmount && (!rateAt || quoteStale) && (
                  <p className="text-center text-xs mt-2 font-semibold" style={{ color:'#b45309' }}>
                    The live rupee rate is unavailable right now. Try again in a moment, or switch to USDC to pay.
                  </p>
                )}
                {/* Hint under pay button */}
                {isConnected && onArc && (!isAddress(payTo) || !payAmount) && (
                  <p className="text-center text-xs mt-2" style={{ color:textMuted }}>
                    {!payTo ? 'Enter a recipient address or scan their QR code' : !isAddress(payTo) ? 'Enter a valid wallet address (0x…)' : 'Enter an amount to continue'}
                  </p>
                )}
              </>
            )}
          </div>
        )}

        {/* RECEIVE TAB */}
        {tab === 'receive' && (
          <div className="rounded-2xl p-5 text-center" style={cardStyle}>
            <h2 className="font-bold text-base mb-4" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Receive USDC</h2>

            {address ? (
              <>
                {/* Shop name input */}
                <div className="mb-4 text-left" style={innerStyle}>
                  <div className="rounded-xl p-3">
                    <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Shop / Your Name (optional)</label>
                    <input
                      value={shopName}
                      onChange={e => { setShopName(e.target.value); localStorage.setItem('bachat_shopName', e.target.value) }}
                      placeholder="e.g. Sharma Kirana Store"
                      className="w-full bg-transparent text-base font-bold outline-none"
                      style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}
                      maxLength={40}
                    />
                  </div>
                </div>

                {/* Merchant QR card */}
                <div ref={qrCardRef} className="mx-auto mb-3 rounded-3xl overflow-hidden inline-block" style={{
                  background: 'linear-gradient(135deg,#1e3a8a 0%,#4c1d95 100%)',
                  padding: '20px 24px 16px',
                  boxShadow: '0 8px 32px rgba(30,58,138,0.35)',
                  minWidth: 240,
                }}>
                  {shopName && (
                    <div style={{
                      fontFamily: 'Space Grotesk, sans-serif',
                      fontWeight: 800,
                      fontSize: shopName.length > 20 ? 18 : 22,
                      letterSpacing: '-0.03em',
                      background: 'linear-gradient(90deg,#93c5fd,#c4b5fd,#f9a8d4)',
                      WebkitBackgroundClip: 'text',
                      WebkitTextFillColor: 'transparent',
                      marginBottom: 12,
                      lineHeight: 1.2,
                    }}>
                      {shopName}
                    </div>
                  )}
                  <div className="rounded-2xl p-3 inline-block" style={{ background: 'white' }}>
                    <QRCodeSVG value={shareLink || `https://bachatpay.xyz/?to=${address}`} size={180} />
                  </div>
                  <div style={{ marginTop: 10, color: 'rgba(255,255,255,0.7)', fontSize: 11, fontFamily: 'Space Grotesk,sans-serif' }}>
                    Scan to pay USDC on Arc
                  </div>
                  {receiveInrMode && receiveInr && (
                    <div style={{ marginTop: 4, color: 'white', fontSize: 15, fontWeight: 700, fontFamily: 'Space Grotesk,sans-serif' }}>
                      Pay ₹{receiveInr} in USDC
                    </div>
                  )}
                  {!receiveInrMode && receiveAmount && (
                    <div style={{ marginTop: 4, color: 'white', fontSize: 15, fontWeight: 700, fontFamily: 'Space Grotesk,sans-serif' }}>
                      {toInr(receiveAmount)} · ${receiveAmount} USDC
                    </div>
                  )}
                </div>

                {/* Accepted networks */}
                <div className="mb-3 flex flex-wrap items-center justify-center gap-1.5">
                  <span className="text-xs font-semibold" style={{ color:textMuted }}>You receive USDC on Arc. Payers can bridge in from:</span>
                  {[
                    { name: 'Base', color: '#0052ff' },
                    { name: 'Arbitrum', color: '#28a0f0' },
                    { name: 'Optimism', color: '#ff0420' },
                    { name: 'Polygon', color: '#8247e5' },
                  ].map(n => (
                    <span key={n.name} className="flex items-center gap-1 rounded-full px-2 py-0.5 text-xs font-semibold" style={{ background: n.color + '18', color: n.color, border: `1px solid ${n.color}33` }}>
                      <span style={{ width: 6, height: 6, borderRadius: '50%', background: n.color, display: 'inline-block' }} />
                      {n.name}
                    </span>
                  ))}
                </div>

                <p className="text-xs font-mono mb-4 px-2 break-all" style={{ color:textMuted }}>{address}</p>

                {/* Request amount (rupees by default, rate is locked on the payer's side) */}
                <div className="mb-4 text-left" style={innerStyle}>
                  <div className="rounded-xl p-3">
                    <div className="flex items-center justify-between mb-1">
                      <label className="text-xs font-semibold block" style={{ color:textMuted }}>
                        {receiveInrMode ? 'Request amount in rupees (optional)' : 'Request amount in USDC (optional)'}
                      </label>
                      <button
                        onClick={() => { setReceiveInrMode(m => !m); setReceiveInr(''); setReceiveAmount('') }}
                        className="text-xs font-bold px-2.5 py-1 rounded-full"
                        style={{ background:'rgba(59,130,246,0.12)', color:'#1d4ed8' }}>
                        {receiveInrMode ? '$ Use USDC' : '₹ Use rupees'}
                      </button>
                    </div>
                    <input
                      value={receiveInrMode ? receiveInr : receiveAmount}
                      onChange={e => receiveInrMode ? setReceiveInr(e.target.value) : setReceiveAmount(e.target.value)}
                      placeholder={receiveInrMode ? '100' : '0.00'}
                      type="number"
                      inputMode="decimal"
                      className="w-full bg-transparent text-xl font-bold outline-none tabular-nums"
                      style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}
                    />
                    {receiveInrMode && receiveInr && (
                      <p className="text-xs mt-1" style={{ color:textMuted }}>
                        The payer's app locks a fresh USDC rate when they pay, so you receive about ₹{receiveInr} in USDC.
                      </p>
                    )}
                  </div>
                </div>

                {/* Quick receive chips */}
                <div className="flex gap-2 mb-4 justify-center flex-wrap">
                  {(receiveInrMode ? ['50', '100', '500', '1000'] : QUICK_AMOUNTS).map(a => (
                    <button key={a} onClick={() => receiveInrMode ? setReceiveInr(a) : setReceiveAmount(a)}
                      className="rounded-full px-3 py-1.5 text-xs font-semibold"
                      style={(receiveInrMode ? receiveInr : receiveAmount) === a
                        ? { background:'#1d4ed8', color:'white' }
                        : { background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                      {receiveInrMode ? `₹${a}` : `$${a}`}
                    </button>
                  ))}
                </div>

                <div className="grid grid-cols-3 gap-2 mb-2">
                  <button onClick={() => { void navigator.clipboard.writeText(shareLink); toast.success('Link copied!') }}
                    className="flex flex-col items-center gap-1 rounded-xl py-3 text-xs font-semibold"
                    style={{ background:'rgba(59,130,246,0.08)', color:'#1d4ed8' }}>
                    <Copy size={18} /> Copy
                  </button>
                  <button onClick={() => void handleShare()}
                    className="flex flex-col items-center gap-1 rounded-xl py-3 text-xs font-semibold"
                    style={{ background:'rgba(59,130,246,0.08)', color:'#1d4ed8' }}>
                    <Share2 size={18} /> Share
                  </button>
                  <button onClick={handleWhatsApp}
                    className="flex flex-col items-center gap-1 rounded-xl py-3 text-xs font-semibold"
                    style={{ background:'rgba(37,211,102,0.1)', color:'#16a34a' }}>
                    <span className="text-lg leading-none">💬</span> WhatsApp
                  </button>
                </div>
                {/* Download + Print */}
                <div className="grid grid-cols-2 gap-2">
                  <button onClick={handleDownloadQR}
                    className="flex items-center justify-center gap-2 rounded-xl py-3 text-sm font-semibold"
                    style={{ background:'linear-gradient(135deg,#3b82f6,#8b5cf6)', color:'white' }}>
                    <ExternalLink size={16} /> Download PNG
                  </button>
                  <button onClick={handlePrintQR}
                    className="flex items-center justify-center gap-2 rounded-xl py-3 text-sm font-semibold"
                    style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8', border:'1.5px solid rgba(59,130,246,0.3)' }}>
                    🖨️ Print
                  </button>
                </div>
              </>
            ) : (
              <div className="py-12 flex flex-col items-center gap-4">
                <div className="flex size-16 items-center justify-center rounded-full" style={{ background:'linear-gradient(135deg,#3b82f6,#8b5cf6)' }}>
                  <QrCode size={28} color="white" />
                </div>
                <div>
                  <p className="text-base font-semibold mb-1" style={{ color:textMain }}>Your payment QR</p>
                  <p className="text-sm" style={{ color:textMuted }}>Connect your wallet to generate your QR code</p>
                </div>
                <ConnectKitButton />
              </div>
            )}
          </div>
        )}

        {/* HISTORY TAB */}
        {tab === 'history' && (
          <div className="rounded-2xl p-4" style={cardStyle}>
            <div className="flex items-center justify-between mb-4">
              <h2 className="font-bold text-base" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Transaction History</h2>
              {historyLoading && <Loader2 size={14} className="animate-spin" style={{ color:textMuted }} />}
              {!historyLoading && onchainHistory.length > 0 && (
                <span className="text-xs font-semibold px-2 py-0.5 rounded-full" style={{ background:'rgba(16,185,129,0.12)', color:'#059669' }}>Live from Arc</span>
              )}
            </div>
            {!address ? (
              <p className="text-sm text-center py-8" style={{ color:textMuted }}>Connect wallet to see your transactions</p>
            ) : mergedHistory.length === 0 && !historyLoading ? (
              <p className="text-sm text-center py-8" style={{ color:textMuted }}>No transactions yet — send your first USDC!</p>
            ) : (
              <div className="space-y-2">
                {mergedHistory.map(h => (
                  <a key={h.hash} href={`${EXPLORER}/tx/${h.hash}`} target="_blank" rel="noopener noreferrer"
                    className="flex items-center gap-3 rounded-xl px-3 py-3 transition active:scale-95"
                    style={{ background: dk ? 'rgba(255,255,255,0.06)' : 'rgba(255,255,255,0.5)' }}>
                    <div className="flex size-10 flex-shrink-0 items-center justify-center rounded-full text-lg"
                      style={{ background: h.note === 'Committee' ? 'rgba(124,58,237,0.12)' : h.note === 'Vault' ? 'rgba(234,179,8,0.12)' : h.dir === 'out' ? 'rgba(239,68,68,0.1)' : 'rgba(16,185,129,0.1)' }}>
                      {h.note === 'Committee' ? '🤝' : h.note === 'Vault' ? '🔒' : h.dir === 'out' ? <Send size={16} style={{ color:'#dc2626' }} /> : <ArrowDownLeft size={16} style={{ color:'#059669' }} />}
                    </div>
                    <div className="flex-1 min-w-0">
                      <p className="text-sm font-semibold truncate" style={{ color:textMain }}>
                        {h.note === 'Committee' ? 'Committee Contribution' : h.note === 'Vault' ? 'Vault Deposit' : h.dir === 'out' ? `To ${resolveLabel(h.to, contacts, favs)}` : `From ${resolveLabel(h.to, contacts, favs)}`}
                      </p>
                      <p className="text-xs truncate" style={{ color:textMuted }}>
                        {h.note || 'USDC transfer'} · {fmtDate(h.ts)}
                      </p>
                    </div>
                    <div className="text-right flex-shrink-0">
                      <span className="text-sm font-bold block" style={{ color: h.dir === 'out' ? '#dc2626' : '#059669' }}>
                        {h.dir === 'out' ? '-' : '+'}${h.amount === '0.00' ? '–' : h.amount}
                      </span>
                      <span className="text-xs" style={{ color:textMuted }}>{h.amount === '0.00' ? '' : toInr(h.amount)}</span>
                    </div>
                  </a>
                ))}
              </div>
            )}
          </div>
        )}

        {/* ── CONTACTS TAB ── */}
        {tab === 'contacts' && (
          <div className="space-y-3">
            {/* Add contact form */}
            <div className="rounded-2xl p-4" style={cardStyle}>
              <h2 className="font-bold text-base mb-3" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Add Contact</h2>
              <div className="space-y-2">
                <div className="rounded-xl p-3" style={innerStyle}>
                  <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Wallet Address</label>
                  <input
                    value={newContactAddr}
                    onChange={e => setNewContactAddr(e.target.value)}
                    placeholder="0x…"
                    className="bp-input w-full bg-transparent text-sm font-mono outline-none"
                    style={{ color:textMain }}
                  />
                </div>
                <div className="grid grid-cols-4 gap-2">
                  <div className="col-span-3 rounded-xl p-3" style={innerStyle}>
                    <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Name</label>
                    <input
                      value={newContactName}
                      onChange={e => setNewContactName(e.target.value)}
                      placeholder="Sharma Ji, Rohit…"
                      className="bp-input w-full bg-transparent text-sm outline-none"
                      style={{ color:textMain }}
                    />
                  </div>
                  <div className="rounded-xl p-3" style={innerStyle}>
                    <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Icon</label>
                    <input
                      value={newContactEmoji}
                      onChange={e => setNewContactEmoji(e.target.value)}
                      placeholder="🏪"
                      className="w-full bg-transparent text-lg outline-none text-center"
                      style={{ color:textMain }}
                      maxLength={2}
                    />
                  </div>
                </div>
                <button
                  onClick={() => {
                    if (!isAddress(newContactAddr) || !newContactName.trim()) {
                      toast.error('Enter a valid address and name')
                      return
                    }
                    saveContact({ address: newContactAddr, name: newContactName.trim(), emoji: newContactEmoji.trim() || undefined })
                    setNewContactAddr(''); setNewContactName(''); setNewContactEmoji('')
                    toast.success('Contact saved!')
                  }}
                  className="flex w-full items-center justify-center gap-2 rounded-xl py-3 text-sm font-bold text-white"
                  style={{ background:'linear-gradient(135deg,#1d4ed8,#7c3aed)' }}
                >
                  <BookUser size={16} /> Save Contact
                </button>
              </div>
            </div>

            {/* Contacts list */}
            <div className="rounded-2xl p-4" style={cardStyle}>
              <div className="flex items-center justify-between mb-3">
                <h2 className="font-bold text-base" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>
                  Saved Contacts
                </h2>
                <span className="text-xs px-2 py-0.5 rounded-full font-semibold" style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>{contacts.length}</span>
              </div>
              {contacts.length === 0 ? (
                <div className="py-10 text-center">
                  <BookUser size={40} className="mx-auto mb-3 opacity-30" style={{ color:textMuted }} />
                  <p className="text-sm font-semibold mb-1" style={{ color:textMain }}>No contacts yet</p>
                  <p className="text-xs" style={{ color:textMuted }}>Add a wallet address above to save someone as a contact</p>
                </div>
              ) : (
                <div className="space-y-2">
                  {contacts.map(c => (
                    <div key={c.address} className="flex items-center gap-3 rounded-xl px-3 py-3"
                      style={{ background: dk ? 'rgba(255,255,255,0.06)' : 'rgba(59,130,246,0.04)', border:`1px solid ${dk ? 'rgba(255,255,255,0.08)' : 'rgba(59,130,246,0.1)'}` }}>
                      <div className="flex size-10 flex-shrink-0 items-center justify-center rounded-full text-lg"
                        style={{ background:'linear-gradient(135deg,#3b82f6,#8b5cf6)' }}>
                        {c.emoji || <span className="text-white text-sm font-bold">{c.name.slice(0,1).toUpperCase()}</span>}
                      </div>
                      <div className="flex-1 min-w-0">
                        <p className="text-sm font-bold" style={{ color:textMain }}>{c.name}</p>
                        <p className="text-xs font-mono truncate" style={{ color:textMuted }}>{c.address.slice(0,10)}…{c.address.slice(-6)}</p>
                      </div>
                      <div className="flex gap-1.5">
                        <button
                          onClick={() => { setPayTo(c.address); setTab('pay') }}
                          className="flex items-center gap-1 rounded-lg px-2.5 py-1.5 text-xs font-semibold"
                          style={{ background:'rgba(29,78,216,0.1)', color:'#1d4ed8' }}
                        >
                          <ArrowUpRight size={12} /> Pay
                        </button>
                        <button
                          onClick={() => { void navigator.clipboard.writeText(c.address); toast.success('Address copied!') }}
                          className="flex items-center gap-1 rounded-lg px-2.5 py-1.5 text-xs font-semibold"
                          style={{ background:'rgba(59,130,246,0.08)', color:'#6b7c99' }}
                        >
                          <Copy size={12} />
                        </button>
                        <button
                          onClick={() => { deleteContact(c.address); toast.success('Contact removed') }}
                          className="flex items-center gap-1 rounded-lg px-2.5 py-1.5 text-xs font-semibold"
                          style={{ background:'rgba(239,68,68,0.08)', color:'#dc2626' }}
                        >
                          <Trash2 size={12} />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}

        {/* ── VAULT TAB ── */}
        {tab === 'vault' && <><VersionToggle value={vaultVer} onChange={setVaultVer} dark={darkMode} /><Suspense fallback={<div className="flex justify-center py-16"><Loader2 className="animate-spin text-blue-500" size={32} /></div>}>{vaultVer === 'new' ? <VaultTabV2 toInr={toInr} /> : <VaultTab toInr={toInr} />}</Suspense></>}

        {/* ── CHIT FUND TAB ── */}
        {tab === 'chit' && <><VersionToggle value={chitVer} onChange={setChitVer} dark={darkMode} /><Suspense fallback={<div className="flex justify-center py-16"><Loader2 className="animate-spin text-blue-500" size={32} /></div>}>{chitVer === 'new' ? <ChitFundV2Tab toInr={toInr} darkMode={darkMode} resolveLabel={(a: string) => resolveLabel(a, contacts, favs)} /> : <ChitFundTab toInr={toInr} darkMode={darkMode} resolveLabel={(a: string) => resolveLabel(a, contacts, favs)} />}</Suspense></>}

      </main>

      {/* ── BOTTOM NAV ── */}
      <nav className="fixed bottom-0 inset-x-0 z-20" style={{
        background: dk ? 'rgba(10,14,28,0.96)' : 'rgba(255,255,255,0.96)',
        backdropFilter: 'blur(24px)',
        WebkitBackdropFilter: 'blur(24px)',
        borderTop: dk ? '1px solid rgba(255,255,255,0.07)' : '1px solid rgba(0,0,0,0.06)',
        boxShadow: '0 -4px 24px rgba(0,0,0,0.08)',
        paddingBottom: 'env(safe-area-inset-bottom, 8px)',
      }}>
        <div className="mx-auto max-w-md flex">
          {([
            { id: 'home', icon: <Wallet size={19} />, label: 'Home' },
            { id: 'pay', icon: <Send size={19} />, label: 'Pay' },
            { id: 'receive', icon: <QrCode size={19} />, label: 'Receive' },
            { id: 'vault', icon: <PiggyBankIcon size={19} />, label: 'Vault' },
            { id: 'chit', icon: <Users size={19} />, label: 'Chit' },
            { id: 'history', icon: <History size={19} />, label: 'History' },
            { id: 'contacts', icon: <BookUser size={19} />, label: 'Contacts' },
          ] as { id: Tab; icon: React.ReactNode; label: string }[]).map(({ id, icon, label }) => {
            const active = tab === id
            return (
              <button key={id} onClick={() => setTab(id)}
                className="flex flex-1 flex-col items-center gap-0.5 pt-2.5 pb-1 transition-all relative"
                style={{ color: active ? '#6366f1' : (dk ? '#3d5070' : '#94a3b8') }}>
                {/* Active pill background */}
                {active && (
                  <div style={{
                    position:'absolute', top:6, left:'50%', transform:'translateX(-50%)',
                    width:40, height:32, borderRadius:10,
                    background: dk ? 'rgba(99,102,241,0.18)' : 'rgba(99,102,241,0.1)',
                  }} />
                )}
                <span style={{ position:'relative' }}>{icon}</span>
                <span className="text-xs font-semibold" style={{ fontSize:10, position:'relative' }}>{label}</span>
              </button>
            )
          })}
        </div>
      </nav>

      {/* ── SPLIT BILL SHEET ── */}
      {showSplit && (
        <div className="fixed inset-0 z-30 flex items-end" style={{ background:'rgba(0,0,0,0.4)' }} onClick={() => setShowSplit(false)}>
          <div className="w-full rounded-t-3xl p-6" style={{ ...cardStyle, maxWidth:448, margin:'0 auto' }} onClick={e => e.stopPropagation()}>
            <div className="mb-1 h-1 w-10 rounded-full mx-auto" style={{ background: dk ? 'rgba(255,255,255,0.2)' : '#d1d5db' }} />
            <h3 className="font-bold text-base mb-4 mt-2" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Split Bill</h3>

            <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Total amount ($)</label>
            <input value={splitTotal} onChange={e => setSplitTotal(e.target.value)}
              placeholder="0.00" type="number" inputMode="decimal"
              className="w-full rounded-xl p-3 mb-3 text-xl font-bold outline-none tabular-nums"
              style={{ ...innerStyle, color:textMain, fontFamily:'Space Grotesk,sans-serif' }} />

            <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Number of people</label>
            <div className="flex gap-2 mb-4">
              {['2','3','4','5','6'].map(n => (
                <button key={n} onClick={() => setSplitPeople(n)}
                  className="flex-1 rounded-xl py-2.5 text-sm font-bold transition"
                  style={splitPeople === n ? { background:'#1d4ed8', color:'white' } : { background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                  {n}
                </button>
              ))}
            </div>

            {splitTotal && splitPeople && (
              <div className="mb-4 rounded-xl p-3 text-center" style={{ background:'rgba(59,130,246,0.08)' }}>
                <p className="text-xs" style={{ color:textMuted }}>Each person pays</p>
                <p className="text-2xl font-bold" style={{ color:'#1d4ed8', fontFamily:'Space Grotesk,sans-serif' }}>
                  ${(parseFloat(splitTotal || '0') / parseInt(splitPeople || '1')).toFixed(2)}
                </p>
              </div>
            )}

            <div className="grid grid-cols-2 gap-2">
              <button onClick={() => { void navigator.clipboard.writeText(splitLink); toast.success('Split link copied!') }}
                className="flex items-center justify-center gap-2 rounded-xl py-3 text-sm font-semibold"
                style={{ background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                <Copy size={16} /> Copy Link
              </button>
              <button onClick={() => {
                const msg = encodeURIComponent(`Pay your share: ${splitLink}`)
                window.open(`https://wa.me/?text=${msg}`, '_blank')
              }}
                className="flex items-center justify-center gap-2 rounded-xl py-3 text-sm font-semibold text-white"
                style={{ background:'#25d366' }}>
                <span>💬</span> WhatsApp
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ── ONBOARDING OVERLAY ── */}
      {onboardStep > 0 && (
        <div className="fixed inset-0 z-50 flex items-end justify-center" style={{ background:'rgba(0,0,0,0.65)', backdropFilter:'blur(6px)' }}>
          <div className="w-full max-w-md rounded-t-3xl p-6 pb-10" style={{ ...cardStyle, background: dk ? 'rgba(15,28,53,0.97)' : 'rgba(255,255,255,0.97)' }}>
            {/* Step dots */}
            <div className="flex justify-center gap-2 mb-6">
              {[1,2,3].map(s => (
                <div key={s} className="h-1.5 rounded-full transition-all" style={{ width: s === onboardStep ? 24 : 8, background: s === onboardStep ? '#3b82f6' : (dk ? 'rgba(255,255,255,0.2)' : '#d1d5db') }} />
              ))}
            </div>

            {onboardStep === 1 && (
              <>
                <div className="flex size-16 items-center justify-center rounded-2xl mx-auto mb-4" style={{ background:'linear-gradient(135deg,#1d4ed8,#7c3aed)' }}>
                  <Wallet size={32} color="white" />
                </div>
                <h3 className="text-xl font-bold text-center mb-2" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Welcome to BachatPay</h3>
                <p className="text-sm text-center mb-6 leading-relaxed" style={{ color:textMuted }}>A USDC payments app on Arc, built for India. Pay by QR or link, save toward goals and run chit funds, all onchain with low fees.</p>
                <button onClick={() => setOnboardStep(2)} className="flex w-full items-center justify-center gap-2 rounded-2xl py-4 text-base font-bold text-white" style={{ background:'linear-gradient(135deg,#1d4ed8,#7c3aed)' }}>
                  Get Started <ChevronRight size={18} />
                </button>
              </>
            )}
            {onboardStep === 2 && (
              <>
                <div className="flex size-16 items-center justify-center rounded-2xl mx-auto mb-4" style={{ background:'linear-gradient(135deg,#0891b2,#0e7490)' }}>
                  <TokenUSDC size={32} />
                </div>
                <h3 className="text-xl font-bold text-center mb-2" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Connect your wallet</h3>
                <p className="text-sm text-center mb-3 leading-relaxed" style={{ color:textMuted }}>Tap <strong style={{color:textMain}}>Connect Wallet</strong> above. These wallets work with Arc mainnet:</p>
                {/* Supported wallets grid */}
                <div className="grid grid-cols-3 gap-2 mb-3">
                  {[
                    { name: 'MetaMask', emoji: '🦊' },
                    { name: 'Rabby', emoji: '🐰' },
                    { name: 'Trust Wallet', emoji: '🛡️' },
                    { name: 'Rainbow', emoji: '🌈' },
                    { name: 'Coinbase', emoji: '🔵' },
                    { name: 'OKX Wallet', emoji: '⭕' },
                    { name: 'Phantom', emoji: '👻' },
                  ].map(w => (
                    <div key={w.name} className="rounded-xl p-2 text-center" style={{ background: darkMode ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.04)', border:'1px solid rgba(124,58,237,0.15)' }}>
                      <div className="text-xl mb-0.5">{w.emoji}</div>
                      <p className="text-xs font-semibold" style={{ color:textMain }}>{w.name}</p>
                    </div>
                  ))}
                </div>
                {/* Add Arc network button */}
                <button
                  onClick={() => {
                    const eth = (window as unknown as { ethereum?: { request: (args: { method: string; params: unknown[] }) => Promise<unknown> } }).ethereum
                    void eth?.request({
                      method: 'wallet_addEthereumChain',
                      params: [{ chainId: '0x13b2', chainName: 'Arc', nativeCurrency: { name: 'USDC', symbol: 'USDC', decimals: 18 }, rpcUrls: ['https://rpc.mainnet.arc.io'], blockExplorerUrls: ['https://explorer.arc.io'] }]
                    })
                  }}
                  className="w-full rounded-xl py-2.5 text-sm font-bold mb-3 flex items-center justify-center gap-2"
                  style={{ background:'rgba(59,130,246,0.1)', border:'1px solid rgba(59,130,246,0.25)', color:'#1d4ed8' }}
                >
                  ➕ Add Arc Network to Wallet
                </button>
                <div className="rounded-xl p-3 mb-3 text-center" style={{ background:'rgba(59,130,246,0.08)', border:'1px solid rgba(59,130,246,0.15)' }}>
                  <p className="text-xs font-semibold" style={{ color:'#1d4ed8' }}>Need USDC on Arc? Bridge from Base, Arbitrum, Optimism or Polygon using the Bridge button on the Home screen.</p>
                </div>
                <button onClick={() => setOnboardStep(3)} className="flex w-full items-center justify-center gap-2 rounded-2xl py-4 text-base font-bold text-white" style={{ background:'linear-gradient(135deg,#0891b2,#0e7490)' }}>
                  Next <ChevronRight size={18} />
                </button>
              </>
            )}
            {onboardStep === 3 && (
              <>
                <div className="flex size-16 items-center justify-center rounded-2xl mx-auto mb-4" style={{ background:'linear-gradient(135deg,#16a34a,#15803d)' }}>
                  <Send size={32} color="white" />
                </div>
                <h3 className="text-xl font-bold text-center mb-2" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Pay anyone instantly</h3>
                <p className="text-sm text-center mb-4 leading-relaxed" style={{ color:textMuted }}>Tap <strong style={{color:textMain}}>Pay</strong> to send USDC by address or QR scan. Tap <strong style={{color:textMain}}>Receive</strong> to generate your merchant QR. Save contacts for quick payments.</p>
                <div className="grid grid-cols-3 gap-2 mb-6">
                  {[
                    { icon: <QrCode size={18} />, label: 'Scan QR', color:'#1d4ed8' },
                    { icon: <PiggyBankIcon size={18} />, label: 'Save in Vault', color:'#16a34a' },
                    { icon: <Users size={18} />, label: 'Chit Fund', color:'#7c3aed' },
                  ].map(({ icon, label, color }) => (
                    <div key={label} className="rounded-xl p-3 text-center" style={{ background:`${color}12`, border:`1px solid ${color}22` }}>
                      <div className="flex justify-center mb-1" style={{ color }}>{icon}</div>
                      <p className="text-xs font-semibold" style={{ color }}>{label}</p>
                    </div>
                  ))}
                </div>
                <button onClick={dismissOnboard} className="flex w-full items-center justify-center gap-2 rounded-2xl py-4 text-base font-bold text-white" style={{ background:'linear-gradient(135deg,#16a34a,#15803d)' }}>
                  Let's go!
                </button>
              </>
            )}
            <button onClick={dismissOnboard} className="w-full mt-3 text-xs text-center" style={{ color:textMuted, background:'none', border:'none', cursor:'pointer' }}>Skip</button>
          </div>
        </div>
      )}

      {/* ── BRIDGE SHEET ── */}
      {showBridge && (
        <div className="fixed inset-0 z-30 flex items-end" style={{ background:'rgba(0,0,0,0.4)' }} onClick={() => setShowBridge(false)}>
          <div className="w-full rounded-t-3xl p-6" style={{ ...cardStyle, maxWidth:448, margin:'0 auto' }} onClick={e => e.stopPropagation()}>
            <div className="mb-1 h-1 w-10 rounded-full mx-auto" style={{ background: dk ? 'rgba(255,255,255,0.2)' : '#d1d5db' }} />
            <h3 className="font-bold text-base mb-1 mt-2" style={{ color:textMain, fontFamily:'Space Grotesk,sans-serif' }}>Bridge USDC to Arc</h3>
            <p className="text-xs mb-4" style={{ color:textMuted }}>Move USDC from another chain to Arc for low fees</p>

            <label className="text-xs font-semibold mb-2 block" style={{ color:textMuted }}>From chain</label>
            <div className="flex gap-2 mb-4 flex-wrap">
              {BRIDGE_CHAINS.map(b => (
                <button key={b.label} onClick={() => setBridgeFrom(b)}
                  className="rounded-xl px-3 py-2 text-xs font-bold transition"
                  style={bridgeFrom.label === b.label ? { background:'#1d4ed8', color:'white' } : { background:'rgba(59,130,246,0.1)', color:'#1d4ed8' }}>
                  {b.label}
                </button>
              ))}
            </div>

            <label className="text-xs font-semibold mb-1 block" style={{ color:textMuted }}>Amount (USDC)</label>
            <input value={bridgeAmount} onChange={e => setBridgeAmount(e.target.value)}
              placeholder="0.00" type="number" inputMode="decimal"
              className="w-full rounded-xl p-3 mb-4 text-xl font-bold outline-none tabular-nums"
              style={{ ...innerStyle, color:textMain, fontFamily:'Space Grotesk,sans-serif' }} />

            <button onClick={() => void handleBridge()}
              disabled={!isConnected || !bridgeAmount || bridgeStep === 'bridging'}
              className="flex w-full items-center justify-center gap-2 rounded-2xl py-4 text-base font-bold text-white disabled:opacity-50"
              style={{ background:'linear-gradient(135deg,#1d4ed8,#7c3aed)', minHeight:56 }}>
              {bridgeStep === 'bridging'
                ? <><Loader2 size={18} className="animate-spin" /> Bridging…</>
                : bridgeStep === 'done'
                  ? <><CheckCircle2 size={18} /> Bridged!</>
                  : <>Bridge {bridgeAmount ? `$${bridgeAmount}` : ''} USDC to Arc</>}
            </button>
          </div>
        </div>
      )}
    </div>
  )
}
