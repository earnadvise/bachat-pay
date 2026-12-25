/**
 * One committee (ChitFundV2): roster, status and the actions each member can take.
 */
import { useEffect, useState } from 'react'
import { useAccount, useConfig, useWriteContract } from 'wagmi'
import { readContract, readContracts, waitForTransactionReceipt } from 'wagmi/actions'
import { erc20Abi } from 'viem'
import { toast } from 'sonner'
import { ArrowLeft, Loader2, CheckCircle2, Clock, Gift, ShieldCheck, Copy, ExternalLink } from 'lucide-react'
import { V2, CHIT_FUND_V2_ABI } from './contractsV2'
import { ARC_CHAIN_ID, USDC, EXPLORER, fmt, errText, STATE_LABEL, type FundV2, type Theme } from './chitV2Shared'

interface Props {
  fundId: bigint
  fund: FundV2
  theme: Theme
  toInr: (u: string | number) => string
  resolveLabel: (addr: string) => string
  onBack: () => void
  onChanged: () => Promise<void> | void
}

interface MemberInfo { joined: boolean; deposit: bigint; paid: boolean }

export default function ChitFundV2Detail({ fundId, fund, theme: t, toInr, resolveLabel, onBack, onChanged }: Props) {
  const { address } = useAccount()
  const config = useConfig()
  const { writeContractAsync } = useWriteContract()
  const [busy, setBusy] = useState('')
  const [lastTx, setLastTx] = useState<`0x${string}` | undefined>()
  const [info, setInfo] = useState<Record<string, MemberInfo>>({})
  const [roundComplete, setRoundComplete] = useState(false)
  const [now, setNow] = useState(() => Math.floor(Date.now() / 1000))

  useEffect(() => {
    const id = setInterval(() => setNow(Math.floor(Date.now() / 1000)), 15_000)
    return () => clearInterval(id)
  }, [])

  // Load every member's status (joined, deposit left, paid this round)
  useEffect(() => {
    let cancelled = false
    void (async () => {
      try {
        const calls = fund.members.flatMap(m => ([
          { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'joined', args: [fundId, m as `0x${string}`], chainId: ARC_CHAIN_ID },
          { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'depositOf', args: [fundId, m as `0x${string}`], chainId: ARC_CHAIN_ID },
          { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'hasPaid', args: [fundId, fund.currentRound, m as `0x${string}`], chainId: ARC_CHAIN_ID },
        ] as const))
        const res = await readContracts(config, { contracts: calls })
        if (cancelled) return
        const next: Record<string, MemberInfo> = {}
        fund.members.forEach((m, i) => {
          next[m.toLowerCase()] = {
            joined: res[i * 3].result === true,
            deposit: (res[i * 3 + 1].result as bigint | undefined) ?? 0n,
            paid: res[i * 3 + 2].result === true,
          }
        })
        setInfo(next)
        if (fund.state === 1) {
          const done = await readContract(config, { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName: 'isRoundComplete', args: [fundId], chainId: ARC_CHAIN_ID })
          if (!cancelled) setRoundComplete(done === true)
        }
      } catch { /* keep the previous values */ }
    })()
    return () => { cancelled = true }
  }, [config, fundId, fund])

  const send = async (label: string, req: Parameters<typeof writeContractAsync>[0]) => {
    const hash = await writeContractAsync(req)
    setLastTx(hash)
    toast(label)
    await waitForTransactionReceipt(config, { hash, chainId: ARC_CHAIN_ID })
  }
  const approveIfNeeded = async (amount: bigint) => {
    if (!address) return
    const allowance = await readContract(config, { address: USDC, abi: erc20Abi, functionName: 'allowance', args: [address, V2.chitFund], chainId: ARC_CHAIN_ID })
    if (allowance < amount) {
      await send('Step 1/2: Approving USDC…', { address: USDC, abi: erc20Abi, functionName: 'approve', args: [V2.chitFund, amount], chainId: ARC_CHAIN_ID })
    }
  }
  const run = async (key: string, okMsg: string, fn: () => Promise<void>) => {
    setBusy(key)
    try { await fn(); toast.success(okMsg); await onChanged() } catch (e) { toast.error(errText(e)) } finally { setBusy('') }
  }
  const call = (functionName: 'contribute' | 'disburse' | 'settleRound' | 'cancelFund' | 'withdrawDeposit' | 'joinFund', label: string) =>
    send(label, { address: V2.chitFund, abi: CHIT_FUND_V2_ABI, functionName, args: [fundId], chainId: ARC_CHAIN_ID })

  const me = address?.toLowerCase()
  const mine = me ? info[me] : undefined
  const isMember = !!me && fund.members.some(m => m.toLowerCase() === me)
  const required = fund.installment * fund.depositRounds
  const state = fund.state
  const deadlinePassed = now > Number(fund.roundDeadline)
  const joinOpen = now <= Number(fund.joinDeadline)
  const canCancel = state === 0 && (fund.creator.toLowerCase() === me || !joinOpen)
  const recipient = state === 1 ? fund.members[Number(fund.currentRound) - 1] : undefined
  const myDeposit = mine?.deposit ?? 0n
  const fmtDeadline = (ts: bigint) => new Date(Number(ts) * 1000).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })

  const btn = (enabled: boolean, color = 'linear-gradient(135deg,#2563eb,#1d4ed8)'): React.CSSProperties => ({ background: enabled ? color : '#94a3b8' })
  const cls = 'w-full py-3 rounded-xl font-semibold text-white flex items-center justify-center gap-2'

  return (
    <div className="space-y-4 pb-24 max-w-md mx-auto">
      <button onClick={onBack} className="flex items-center gap-1 text-sm font-semibold" style={{ color: '#2563eb' }}><ArrowLeft size={16} /> All committees</button>

      <div className="rounded-2xl p-4 space-y-2" style={t.card}>
        <div className="flex items-start justify-between gap-2">
          <div>
            <p className="font-bold text-lg" style={{ color: t.text }}>{fund.name} <span className="text-xs font-normal" style={{ color: t.muted }}>#{String(fundId)}</span></p>
            <p className="text-xs" style={{ color: t.muted }}>
              ${fmt(fund.installment)} every {Math.round(Number(fund.roundDuration) / 3600) >= 48 ? `${Math.round(Number(fund.roundDuration) / 86400)} days` : `${Math.max(1, Math.round(Number(fund.roundDuration) / 3600))} hours`} · {String(fund.totalRounds)} members
            </p>
          </div>
          <span className="text-xs font-bold px-2.5 py-1 rounded-full" style={{ background: state === 1 ? 'rgba(37,99,235,0.12)' : state === 2 ? 'rgba(22,163,74,0.14)' : 'rgba(100,116,139,0.15)', color: state === 1 ? '#1d4ed8' : state === 2 ? '#15803d' : t.muted }}>
            {state === 1 ? `Round ${fund.currentRound} of ${fund.totalRounds}` : STATE_LABEL[state] ?? 'Unknown'}
          </span>
        </div>
        <div className="rounded-xl p-3 text-xs space-y-1" style={t.inner}>
          <p style={{ color: t.text }}><ShieldCheck size={12} className="inline mr-1" style={{ color: '#16a34a' }} />Joining deposit: <b>${fmt(required)}</b> ({String(fund.depositRounds)} installment{fund.depositRounds > 1n ? 's' : ''}) {toInr(fmt(required)) ? `· ${toInr(fmt(required))}` : ''}</p>
          <p style={{ color: t.muted }}>The deposit pays any installment a member misses, and is returned at the end. If a member's deposit runs out, the pot can be short.</p>
        </div>
        {state === 1 && recipient && (
          <p className="text-sm" style={{ color: t.text }}><Gift size={14} className="inline mr-1" style={{ color: '#d97706' }} />This round's pot goes to <b>{resolveLabel(recipient)}</b>{recipient.toLowerCase() === me ? ' (you)' : ''}</p>
        )}
        {state === 1 && <p className="text-xs" style={{ color: t.muted }}><Clock size={12} className="inline mr-1" />Round deadline: {fmtDeadline(fund.roundDeadline)}{deadlinePassed ? ' (passed)' : ''}</p>}
        {state === 0 && <p className="text-xs" style={{ color: t.muted }}>{String(fund.joinedCount)} of {String(fund.totalRounds)} members have joined. {joinOpen ? `Join by ${fmtDeadline(fund.joinDeadline)}.` : 'The joining window has ended.'}</p>}
      </div>

      {/* Roster */}
      <div className="rounded-2xl p-4 space-y-2" style={t.card}>
        <p className="text-sm font-semibold" style={{ color: t.text }}>Members and payout order</p>
        {fund.members.map((m, i) => {
          const mi = info[m.toLowerCase()]
          const isRecipient = state === 1 && i === Number(fund.currentRound) - 1
          const received = (state === 1 && i < Number(fund.currentRound) - 1) || state === 2
          return (
            <div key={m} className="flex items-center justify-between rounded-xl px-3 py-2" style={{ ...t.inner, outline: isRecipient ? '2px solid rgba(217,119,6,0.5)' : 'none' }}>
              <div className="min-w-0">
                <p className="text-sm font-medium truncate" style={{ color: t.text }}>{i + 1}. {resolveLabel(m)}{m.toLowerCase() === me ? ' (you)' : ''}</p>
                <p className="text-xs" style={{ color: t.muted }}>
                  {mi ? (mi.joined ? `Deposit left $${fmt(mi.deposit)}` : 'Has not joined yet') : '…'}{received ? ' · received the pot' : ''}{isRecipient ? ' · gets the pot now' : ''}
                </p>
              </div>
              {state === 1 && mi && (mi.paid ? <CheckCircle2 size={18} style={{ color: '#16a34a' }} /> : <Clock size={18} style={{ color: '#d97706' }} />)}
              {state === 0 && mi && (mi.joined ? <CheckCircle2 size={18} style={{ color: '#16a34a' }} /> : <Clock size={18} style={{ color: '#94a3b8' }} />)}
            </div>
          )
        })}
      </div>

      {/* Actions */}
      <div className="space-y-2">
        {state === 0 && isMember && mine && !mine.joined && joinOpen && (
          <button className={cls} style={btn(!busy)} disabled={!!busy}
            onClick={() => void run('join', 'You joined!', async () => { await approveIfNeeded(required); await call('joinFund', 'Joining…') })}>
            {busy === 'join' ? <Loader2 size={16} className="animate-spin" /> : <><ShieldCheck size={16} /> Join and lock ${fmt(required)} deposit</>}
          </button>
        )}
        {state === 0 && mine?.joined && <p className="text-sm text-center" style={{ color: t.muted }}>You have joined. Waiting for the other members.</p>}
        {state === 1 && isMember && mine && !mine.paid && (
          <button className={cls} style={btn(!busy)} disabled={!!busy}
            onClick={() => void run('pay', 'Installment paid!', async () => { await approveIfNeeded(fund.installment); await call('contribute', 'Paying…') })}>
            {busy === 'pay' ? <Loader2 size={16} className="animate-spin" /> : <>Pay my installment ${fmt(fund.installment)}</>}
          </button>
        )}
        {state === 1 && isMember && mine?.paid && !roundComplete && <p className="text-sm text-center" style={{ color: t.muted }}>You have paid this round.</p>}
        {state === 1 && isMember && roundComplete && (
          <button className={cls} style={btn(!busy, 'linear-gradient(135deg,#d97706,#b45309)')} disabled={!!busy}
            onClick={() => void run('release', 'Pot released!', () => call('disburse', 'Releasing the pot…'))}>
            {busy === 'release' ? <Loader2 size={16} className="animate-spin" /> : <><Gift size={16} /> Release the pot</>}
          </button>
        )}
        {state === 1 && isMember && deadlinePassed && !roundComplete && (
          <button className={cls} style={btn(!busy, 'linear-gradient(135deg,#7c3aed,#6d28d9)')} disabled={!!busy}
            onClick={() => void run('settle', 'Round settled!', () => call('settleRound', 'Settling the round…'))}>
            {busy === 'settle' ? <Loader2 size={16} className="animate-spin" /> : <>Deadline passed: settle round (missed installments come from deposits)</>}
          </button>
        )}
        {(state === 2 || state === 3) && myDeposit > 0n && (
          <button className={cls} style={btn(!busy, 'linear-gradient(135deg,#16a34a,#15803d)')} disabled={!!busy}
            onClick={() => void run('refund', 'Deposit returned!', () => call('withdrawDeposit', 'Returning your deposit…'))}>
            {busy === 'refund' ? <Loader2 size={16} className="animate-spin" /> : <>Withdraw my deposit ${fmt(myDeposit)}</>}
          </button>
        )}
        {canCancel && (
          <button className="w-full py-2.5 rounded-xl text-sm font-semibold" style={{ background: 'rgba(220,38,38,0.1)', color: '#dc2626' }} disabled={!!busy}
            onClick={() => { if (window.confirm('Cancel this committee? Members who already joined can take their deposits back.')) void run('cancel', 'Committee cancelled', () => call('cancelFund', 'Cancelling…')) }}>
            {busy === 'cancel' ? 'Cancelling…' : 'Cancel this committee'}
          </button>
        )}
        <button className="w-full py-2.5 rounded-xl text-sm font-semibold flex items-center justify-center gap-2" style={{ background: 'rgba(37,99,235,0.08)', color: '#1d4ed8' }}
          onClick={() => { void navigator.clipboard.writeText(`Join my BachatPay committee "${fund.name}" (ID ${fundId}). Open bachatpay.xyz, connect your wallet, go to Committee and tap Join. Deposit: $${fmt(required)} USDC, returned at the end.`); toast.success('Invite copied') }}>
          <Copy size={14} /> Copy invite message
        </button>
        {lastTx && (
          <a href={`${EXPLORER}/tx/${lastTx}`} target="_blank" rel="noreferrer" className="flex items-center gap-1 text-xs justify-center" style={{ color: '#2563eb' }}>
            <ExternalLink size={12} /> View last transaction
          </a>
        )}
      </div>
    </div>
  )
}
