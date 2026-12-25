/**
 * Committees (ChitFundV2): every member locks a deposit when joining. The deposit pays any
 * installment a member misses and is returned at the end.
 */
import { useCallback, useEffect, useState } from 'react'
import { useAccount, useConfig, useWriteContract } from 'wagmi'
import { readContract, readContracts, waitForTransactionReceipt } from 'wagmi/actions'
import { isAddress, parseUnits } from 'viem'
import { toast } from 'sonner'
import { Users, Plus, Loader2, Gift, ShieldCheck, ChevronRight, RefreshCw, X } from 'lucide-react'
import { V2, CHIT_FUND_V2_ABI } from './contractsV2'
import ChitFundV2Detail from './ChitFundV2Detail'
import { ARC_CHAIN_ID, USDC_DECIMALS, fmt, errText, makeTheme, STATE_LABEL, type FundV2 } from './chitV2Shared'

interface Props { toInr: (u: string | number) => string; darkMode?: boolean; resolveLabel?: (addr: string) => string }

const DURATIONS = [
  { label: 'Every week', secs: 7 * 86400 },
  { label: 'Every 2 weeks', secs: 14 * 86400 },
  { label: 'Every month (30 days)', secs: 30 * 86400 },
  { label: 'Every day', secs: 86400 },
  { label: 'Every hour (testing only)', secs: 3600 },
]

export default function ChitFundV2Tab({ toInr, darkMode, resolveLabel: resolveLabelProp }: Props) {
  const resolveLabel = resolveLabelProp ?? ((a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`)
  const t = makeTheme(!!darkMode)
  const { address, isConnected } = useAccount()
  const config = useConfig()
  const { writeContractAsync } = useWriteContract()
  const [view, setView] = useState<'home' | 'create' | 'detail'>('home')
  const [funds, setFunds] = useState<{ id: bigint; fund: FundV2 }[]>([])
  const [loading, setLoading] = useState(false)
  const [selected, setSelected] = useState<bigint | null>(null)
  const [claimable, setClaimable] = useState(0n)
  const [busy, setBusy] = useState('')

  // create form
  const [name, setName] = useState('')
  const [contribution, setContribution] = useState('')
  const [memberInputs, setMemberInputs] = useState<string[]>(['', ''])
  const [durationSecs, setDurationSecs] = useState(DURATIONS[0].secs)
  const [protection, setProtection] = useState<'full' | 'half' | 'min'>('full')

  const refresh = useCallback(async () => {
    if (!address) return
    setLoading(true)
    try {
      const total = Number(await readContract(config, { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'totalFunds', chainId: ARC_CHAIN_ID }))
      const ids = Array.from({ length: Math.min(total, 200) }, (_, i) => BigInt(total - i))
      const res = ids.length === 0 ? [] : await readContracts(config, {
        contracts: ids.map(id => ({ address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'getFund', args: [id], chainId: ARC_CHAIN_ID } as const)),
      })
      const me = address.toLowerCase()
      const mine: { id: bigint; fund: FundV2 }[] = []
      res.forEach((r, i) => {
        if (r.status !== 'success') return
        const f = r.result as unknown as FundV2
        if (f.creator.toLowerCase() === me || f.members.some(m => m.toLowerCase() === me)) mine.push({ id: ids[i], fund: f })
      })
      setFunds(mine)
      setClaimable(await readContract(config, { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'pendingClaims', args: [address], chainId: ARC_CHAIN_ID }))
    } catch { /* keep what is shown */ } finally { setLoading(false) }
  }, [address, config])

  useEffect(() => {
    const first = setTimeout(() => void refresh(), 0)
    const id = setInterval(() => void refresh(), 20_000)
    return () => { clearTimeout(first); clearInterval(id) }
  }, [refresh])

  const validMembers = memberInputs.map(m => m.trim()).filter(m => m.length > 0)
  const allMembers = address ? [address, ...validMembers] : validMembers
  const n = allMembers.length
  const k = protection === 'full' ? n : protection === 'half' ? Math.max(1, Math.ceil(n / 2)) : 1
  const contributionOk = contribution !== '' && parseFloat(contribution) > 0
  const membersOk = n >= 2 && n <= 20 && validMembers.every(m => isAddress(m))
    && new Set(allMembers.map(m => m.toLowerCase())).size === n
  const canCreate = isConnected && name.trim().length > 0 && contributionOk && membersOk && busy === ''
  const perMemberDeposit = contributionOk ? parseFloat(contribution) * k : 0

  const handleCreate = async () => {
    if (!address || !canCreate) return
    setBusy('create')
    try {
      const hash = await writeContractAsync({
        address: V2.chitFund,
        abi: CHIT_FUND_V2_ABI,
        functionName: 'createFund',
        args: [name.trim(), parseUnits(contribution, USDC_DECIMALS), allMembers as `0x${string}`[], BigInt(durationSecs), BigInt(k)],
        chainId: ARC_CHAIN_ID,
      })
      toast('Creating committee…')
      await waitForTransactionReceipt(config, { hash, chainId: ARC_CHAIN_ID })
      toast.success('Committee created! Open it and share the invite with your members.')
      setName(''); setContribution(''); setMemberInputs(['', ''])
      await refresh()
      setView('home')
    } catch (e) { toast.error(errText(e)) } finally { setBusy('') }
  }

  const handleClaim = async () => {
    setBusy('claim')
    try {
      const hash = await writeContractAsync({ address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'claim', chainId: ARC_CHAIN_ID })
      toast('Claiming…')
      await waitForTransactionReceipt(config, { hash, chainId: ARC_CHAIN_ID })
      toast.success('USDC sent to your wallet!')
      await refresh()
    } catch (e) { toast.error(errText(e)) } finally { setBusy('') }
  }

  const sel = selected !== null ? funds.find(f => f.id === selected) : undefined
  if (view === 'detail' && sel) {
    return <ChitFundV2Detail fundId={sel.id} fund={sel.fund} theme={t} toInr={toInr} resolveLabel={resolveLabel} onBack={() => { setView('home'); setSelected(null) }} onChanged={refresh} />
  }

  const input = 'w-full rounded-xl px-4 py-3 text-sm outline-none'

  return (
    <div className="pb-24 pt-2 space-y-4 max-w-md mx-auto">
      <div className="flex items-center justify-between">
        <div>
          <h2 className="text-lg font-bold" style={{ color: t.text }}>Committees</h2>
          <p className="text-xs" style={{ color: t.muted }}>Save together. Every member locks a deposit that covers missed payments.</p>
        </div>
        <div className="flex gap-2">
          <button onClick={() => void refresh()} className="p-2 rounded-xl" style={{ background: 'rgba(37,99,235,0.1)', color: '#2563eb' }} aria-label="Refresh">
            <RefreshCw size={16} className={loading ? 'animate-spin' : ''} />
          </button>
          <button onClick={() => setView(v => v === 'create' ? 'home' : 'create')} className="flex items-center gap-1 px-3 py-2 rounded-xl text-sm font-semibold text-white" style={{ background: 'linear-gradient(135deg,#2563eb,#1d4ed8)' }}>
            <Plus size={16} /> New
          </button>
        </div>
      </div>

      {claimable > 0n && (
        <button onClick={() => void handleClaim()} disabled={busy === 'claim'} className="w-full rounded-2xl p-4 flex items-center justify-between text-left" style={{ background: 'linear-gradient(135deg,#16a34a,#15803d)', color: 'white' }}>
          <span className="flex items-center gap-2 font-semibold"><Gift size={18} /> You can claim ${fmt(claimable)} USDC</span>
          {busy === 'claim' ? <Loader2 size={16} className="animate-spin" /> : <span className="text-sm underline">Claim</span>}
        </button>
      )}

      {view === 'create' && (
        <div className="rounded-2xl p-4 space-y-3" style={t.card}>
          <div className="flex items-center justify-between">
            <h3 className="font-semibold" style={{ color: t.text }}>Start a committee</h3>
            <button onClick={() => setView('home')} aria-label="Close"><X size={18} style={{ color: t.muted }} /></button>
          </div>
          <input className={input} style={t.field} placeholder="Committee name (for example, Family Bachat)" value={name} onChange={e => setName(e.target.value)} />
          <div>
            <label className="text-xs font-medium mb-1 block" style={{ color: t.muted }}>Each member pays, every round (USDC)</label>
            <input className={input} style={t.field} placeholder="10" type="number" inputMode="decimal" min="0" value={contribution} onChange={e => setContribution(e.target.value)} />
            {contributionOk && toInr(contribution) && <p className="text-xs mt-1" style={{ color: t.muted }}>{toInr(contribution)} per member, per round</p>}
            {contributionOk && n >= 2 && <p className="text-xs mt-1 font-semibold" style={{ color: t.text }}>Pot each round: ${(parseFloat(contribution) * n).toFixed(2)} USDC{toInr(parseFloat(contribution) * n) ? ` (${toInr(parseFloat(contribution) * n)})` : ''} ({n} members x ${contribution})</p>}
          </div>
          <div>
            <label className="text-xs font-medium mb-1 block" style={{ color: t.muted }}>Members' wallet addresses (you are member 1)</label>
            <div className="space-y-2">
              <div className="rounded-xl px-4 py-3 text-sm" style={t.inner}><span style={{ color: t.text }}>1. You</span> <span className="text-xs" style={{ color: t.muted }}>{address ? `${address.slice(0, 6)}…${address.slice(-4)}` : 'connect wallet'}</span></div>
              {memberInputs.map((m, i) => (
                <div key={i} className="flex gap-2">
                  <input className={input} style={{ ...t.field, borderColor: m && !isAddress(m.trim()) ? '#dc2626' : undefined }} placeholder={`${i + 2}. Wallet address (0x…)`} value={m} onChange={e => setMemberInputs(arr => arr.map((x, j) => j === i ? e.target.value : x))} />
                  {memberInputs.length > 1 && <button onClick={() => setMemberInputs(arr => arr.filter((_, j) => j !== i))} aria-label="Remove member"><X size={16} style={{ color: t.muted }} /></button>}
                </div>
              ))}
              {memberInputs.length < 19 && <button onClick={() => setMemberInputs(arr => [...arr, ''])} className="text-xs font-semibold" style={{ color: '#2563eb' }}>+ Add another member</button>}
            </div>
            <p className="text-xs mt-1" style={{ color: t.muted }}>The order is fixed once created. Member 1 receives the pot in round 1, member 2 in round 2, and so on. Everyone sees this list before joining.</p>
          </div>
          <select className={input} style={t.field} value={durationSecs} onChange={e => setDurationSecs(Number(e.target.value))}>
            {DURATIONS.map(d => <option key={d.secs} value={d.secs}>{d.label}</option>)}
          </select>
          <div>
            <label className="text-xs font-medium mb-1 block" style={{ color: t.muted }}>Deposit protection</label>
            <select className={input} style={t.field} value={protection} onChange={e => setProtection(e.target.value as 'full' | 'half' | 'min')}>
              <option value="full">Full: deposit = every round (safest, for people who do not know each other)</option>
              <option value="half">Half: deposit = half the rounds</option>
              <option value="min">Minimum: deposit = one round (only for close family)</option>
            </select>
          </div>
          <div className="rounded-xl p-3 space-y-1" style={{ background: 'rgba(37,99,235,0.07)', border: '1px solid rgba(37,99,235,0.18)' }}>
            <p className="text-xs font-semibold" style={{ color: '#1d4ed8' }}><ShieldCheck size={12} className="inline mr-1" />Each member locks ${perMemberDeposit.toFixed(2)} USDC to join ({k} installment{k > 1 ? 's' : ''}). It is returned at the end.</p>
            <p className="text-xs" style={{ color: t.dark ? '#bcd0ff' : '#1e3a8a' }}>
              {k >= n
                ? 'Full protection: if a member stops paying, their deposit covers every remaining installment, so the group cannot lose money.'
                : `Partial protection: a deposit covers ${k} missed installment${k > 1 ? 's' : ''}. If a member stops paying for longer, later pots can be short. Only use this with people you trust.`}
            </p>
          </div>
          {!membersOk && validMembers.length > 0 && <p className="text-xs" style={{ color: '#dc2626' }}>Check the addresses: each must be a valid, different wallet. Between 2 and 20 members in total.</p>}
          <button onClick={() => void handleCreate()} disabled={!canCreate} className="w-full py-3 rounded-xl font-semibold text-white flex items-center justify-center gap-2" style={{ background: canCreate ? 'linear-gradient(135deg,#16a34a,#15803d)' : '#94a3b8' }}>
            {busy === 'create' ? <><Loader2 size={18} className="animate-spin" /> Creating…</> : <><Users size={18} /> Create committee</>}
          </button>
        </div>
      )}

      {view === 'home' && isConnected && funds.length > 0 && (
        <div className="space-y-2">
          {funds.map(({ id, fund }) => (
            <button key={String(id)} onClick={() => { setSelected(id); setView('detail') }} className="w-full rounded-2xl p-4 flex items-center justify-between text-left" style={t.card}>
              <div>
                <p className="font-semibold" style={{ color: t.text }}>{fund.name} <span className="text-xs font-normal" style={{ color: t.muted }}>#{String(id)}</span></p>
                <p className="text-xs" style={{ color: t.muted }}>
                  ${fmt(fund.installment)} per round · {STATE_LABEL[fund.state] ?? ''}{fund.state === 1 ? ` (round ${fund.currentRound} of ${fund.totalRounds})` : fund.state === 0 ? ` (${fund.joinedCount} of ${fund.totalRounds} joined)` : ''}
                </p>
              </div>
              <ChevronRight size={18} style={{ color: t.muted }} />
            </button>
          ))}
        </div>
      )}
      {view === 'home' && isConnected && funds.length === 0 && (
        <div className="rounded-2xl p-8 text-center" style={t.card}>
          <Users size={40} className="mx-auto mb-3" style={{ color: '#2563eb' }} />
          <p className="font-semibold" style={{ color: t.text }}>{loading ? 'Looking for your committees…' : 'No committees yet'}</p>
          <p className="text-sm mt-1" style={{ color: t.muted }}>Start one, or ask the organiser to add your wallet. It will appear here.</p>
        </div>
      )}
      {!isConnected && <div className="rounded-2xl p-6 text-center" style={t.card}><p className="text-sm" style={{ color: t.muted }}>Connect your wallet to see your committees.</p></div>}
    </div>
  )
}
