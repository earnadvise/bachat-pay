import { formatUnits } from 'viem'

export const ARC_CHAIN_ID = 5042
export const USDC = '0x3600000000000000000000000000000000000000' as const
export const USDC_DECIMALS = 6
export const EXPLORER = 'https://explorer.arc.io'

/** Exact USDC amount for display: two decimals from $1 up, and up to six (trimmed) below $1 so small fees never round to $0.00 */
export const fmt = (raw: bigint) => {
  if (raw >= 1_000_000n) return parseFloat(formatUnits(raw, USDC_DECIMALS)).toFixed(2)
  const [whole, frac = ''] = formatUnits(raw, USDC_DECIMALS).split('.')
  return `${whole}.${frac.padEnd(2, '0')}`
}

export const errText = (e: unknown) => {
  const x = e as { shortMessage?: string; message?: string }
  return (x.shortMessage ?? x.message ?? 'Something went wrong').slice(0, 140)
}

export type FundState = 0 | 1 | 2 | 3 // Forming, Active, Completed, Cancelled
export const STATE_LABEL = ['Waiting for members', 'Running', 'Completed', 'Cancelled'] as const

export interface FundV2 {
  creator: string
  name: string
  installment: bigint
  depositRounds: bigint
  currentRound: bigint
  totalRounds: bigint
  roundDuration: bigint
  roundDeadline: bigint
  joinDeadline: bigint
  joinedCount: bigint
  state: number
  members: readonly string[]
}

export interface Theme {
  dark: boolean
  text: string
  muted: string
  card: React.CSSProperties
  inner: React.CSSProperties
  field: React.CSSProperties
}

export function makeTheme(dark: boolean): Theme {
  return {
    dark,
    text: dark ? '#e8eefc' : '#0f1c35',
    muted: dark ? '#9fb0d0' : '#6b7c99',
    card: dark
      ? { background: 'rgba(17,24,39,0.78)', border: '1px solid rgba(255,255,255,0.08)', boxShadow: '0 8px 32px rgba(0,0,0,0.35)' }
      : { background: 'rgba(255,255,255,0.72)', backdropFilter: 'blur(24px) saturate(180%)', WebkitBackdropFilter: 'blur(24px) saturate(180%)', border: '1px solid rgba(255,255,255,0.72)', boxShadow: '0 8px 32px rgba(18,45,69,0.08), inset 0 1px 0 rgba(255,255,255,0.55)' },
    inner: dark ? { background: 'rgba(255,255,255,0.05)' } : { background: 'rgba(0,0,0,0.035)' },
    field: dark
      ? { background: 'rgba(255,255,255,0.07)', border: '1px solid rgba(255,255,255,0.12)', color: '#e8eefc' }
      : { background: 'rgba(255,255,255,0.7)', border: '1px solid rgba(0,0,0,0.1)', color: '#0f1c35' },
  }
}
