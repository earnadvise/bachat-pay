/**
 * BachatVault V2: goal-based savings.
 * The 2% fee applies only when you withdraw before your unlock date
 * (or, if no date is set, before your target is reached).
 */
import { useState } from 'react'
import { useAccount, useConfig, useReadContract, useWriteContract } from 'wagmi'
import { readContract, waitForTransactionReceipt } from 'wagmi/actions'
import { useQueryClient } from '@tanstack/react-query'
import { erc20Abi, parseUnits, formatUnits } from 'viem'
import { toast } from 'sonner'
import { PiggyBank, Lock, Unlock, Plus, Loader2, ExternalLink, CheckCircle2, AlertTriangle, ArrowDownToLine } from 'lucide-react'
import { V2, BACHAT_VAULT_V2_ABI } from './contractsV2'

const ARC_CHAIN_ID = 5042
const USDC = '0x3600000000000000000000000000000000000000' as const
const USDC_DECIMALS = 6
const VAULT = V2.bachatVault
const EXPLORER = 'https://explorer.arc.io'

const card: React.CSSProperties = {
  background: 'rgba(255,255,255,0.72)',
  backdropFilter: 'blur(24px) saturate(180%)',
  WebkitBackdropFilter: 'blur(24px) saturate(180%)',
  border: '1px solid rgba(255,255,255,0.72)',
  boxShadow: '0 8px 32px rgba(18,45,69,0.08), inset 0 1px 0 rgba(255,255,255,0.55)',
}
const field: React.CSSProperties = { background: 'rgba(255,255,255,0.6)', border: '1px solid rgba(0,0,0,0.1)', color: '#0f1c35' }

/** Exact USDC amount for display: two decimals from $1 up, and up to six (trimmed) below $1 so small fees never round to $0.00 */
const fmt = (raw: bigint) => {
  if (raw >= 1_000_000n) return parseFloat(formatUnits(raw, USDC_DECIMALS)).toFixed(2)
  const [whole, frac = ''] = formatUnits(raw, USDC_DECIMALS).split('.')
  return `${whole}.${frac.padEnd(2, '0')}`
}
const fmtDate = (ts: number) => new Date(ts * 1000).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' })
const errText = (e: unknown) => {
  const x = e as { shortMessage?: string; message?: string }
  return (x.shortMessage ?? x.message ?? 'Something went wrong').slice(0, 140)
}

interface Props { toInr: (u: string | number) => string }

export default function VaultTabV2({ toInr }: Props) {
  const { address, isConnected } = useAccount()
  const config = useConfig()
  const qc = useQueryClient()
  const { writeContractAsync } = useWriteContract()
  const [showCreate, setShowCreate] = useState(false)
  const [goalName, setGoalName] = useState('')
  const [targetAmt, setTargetAmt] = useState('')
  const [unlockDate, setUnlockDate] = useState('')
  const [busy, setBusy] = useState('')
  const [lastTx, setLastTx] = useState<`0x${string}` | undefined>()

  const { data: vaultIds } = useReadContract({
    address: VAULT,
    abi: BACHAT_VAULT_V2_ABI,
    functionName: 'getUserVaults',
    args: address ? [address] : undefined,
    chainId: ARC_CHAIN_ID,
    query: { enabled: !!address, refetchInterval: 20_000 },
  })
  const ids = ((vaultIds) ?? []).slice().reverse()

  // Send a transaction and wait until it is confirmed
  const sendAndWait = async (req: Parameters<typeof writeContractAsync>[0]) => {
    const hash = await writeContractAsync(req)
    setLastTx(hash)
    await waitForTransactionReceipt(config, { hash, chainId: ARC_CHAIN_ID })
    return hash
  }
  const refresh = () => qc.invalidateQueries()

  const handleCreate = async () => {
    if (!goalName.trim() || !address) return
    setBusy('create')
    try {
      const unlockTime = unlockDate ? BigInt(Math.floor(new Date(`${unlockDate}T00:00:00`).getTime() / 1000)) : 0n
      const target = targetAmt ? parseUnits(targetAmt, USDC_DECIMALS) : 0n
      toast('Creating vault…')
      await sendAndWait({ address: VAULT, abi: BACHAT_VAULT_V2_ABI, functionName: 'createVault', args: [goalName.trim(), target, unlockTime], chainId: ARC_CHAIN_ID })
      toast.success('Vault created!')
      setGoalName(''); setTargetAmt(''); setUnlockDate(''); setShowCreate(false)
      await refresh()
    } catch (e) { toast.error(errText(e)) } finally { setBusy('') }
  }

  const handleDeposit = async (vaultId: bigint, amountStr: string) => {
    if (!address || !amountStr) return false
    setBusy(`deposit-${vaultId}`)
    try {
      const amount = parseUnits(amountStr, USDC_DECIMALS)
      const allowance = await readContract(config, { address: USDC, abi: erc20Abi, functionName: 'allowance', args: [address, VAULT], chainId: ARC_CHAIN_ID })
      if (allowance < amount) {
        toast('Step 1/2: Approving USDC…')
        await sendAndWait({ address: USDC, abi: erc20Abi, functionName: 'approve', args: [VAULT, amount], chainId: ARC_CHAIN_ID })
      }
      toast(allowance < amount ? 'Step 2/2: Depositing…' : 'Depositing…')
      await sendAndWait({ address: VAULT, abi: BACHAT_VAULT_V2_ABI, functionName: 'deposit', args: [vaultId, amount], chainId: ARC_CHAIN_ID })
      toast.success('Deposited!')
      await refresh()
      return true
    } catch (e) { toast.error(errText(e)); return false } finally { setBusy('') }
  }

  const handleWithdraw = async (vaultId: bigint) => {
    setBusy(`withdraw-${vaultId}`)
    try {
      await sendAndWait({ address: VAULT, abi: BACHAT_VAULT_V2_ABI, functionName: 'withdraw', args: [vaultId], chainId: ARC_CHAIN_ID })
      toast.success('Withdrawal complete!')
      await refresh()
    } catch (e) { toast.error(errText(e)) } finally { setBusy('') }
  }

  return (
    <div className="pb-24 pt-2 space-y-4 max-w-md mx-auto">
      <div className="flex items-center justify-between">
        <div>
          <h2 className="text-lg font-bold" style={{ color: '#0f1c35' }}>Savings goals</h2>
          <p className="text-xs" style={{ color: '#6b7c99' }}>Withdraw any time. A 2% fee applies only before your unlock date.</p>
        </div>
        <button
          onClick={() => setShowCreate(v => !v)}
          className="flex items-center gap-1 px-3 py-2 rounded-xl text-sm font-semibold text-white"
          style={{ background: 'linear-gradient(135deg,#2563eb,#1d4ed8)' }}
        >
          <Plus size={16} /> New goal
        </button>
      </div>

      {showCreate && (
        <div className="rounded-2xl p-4 space-y-3" style={card}>
          <h3 className="font-semibold" style={{ color: '#0f1c35' }}>Create a savings goal</h3>
          <input className="w-full rounded-xl px-4 py-3 text-sm outline-none" style={field} placeholder="Goal name (for example, new phone)" value={goalName} onChange={e => setGoalName(e.target.value)} />
          <input className="w-full rounded-xl px-4 py-3 text-sm outline-none" style={field} placeholder="Target amount in USDC (optional)" type="number" inputMode="decimal" min="0" value={targetAmt} onChange={e => setTargetAmt(e.target.value)} />
          {targetAmt && <p className="text-xs" style={{ color: '#16a34a' }}>Target: ${targetAmt} USDC {toInr(targetAmt) ? `(${toInr(targetAmt)})` : ''}</p>}
          <div>
            <label className="text-xs font-medium mb-1 block" style={{ color: '#6b7c99' }}>Unlock date (optional)</label>
            <input className="w-full rounded-xl px-4 py-3 text-sm outline-none" style={field} type="date" value={unlockDate} onChange={e => setUnlockDate(e.target.value)} />
          </div>
          <div className="flex items-start gap-2 p-3 rounded-xl" style={{ background: 'rgba(37,99,235,0.07)', border: '1px solid rgba(37,99,235,0.18)' }}>
            <AlertTriangle size={14} className="mt-0.5 shrink-0" style={{ color: '#1d4ed8' }} />
            <p className="text-xs" style={{ color: '#1e3a8a' }}>
              {unlockDate
                ? `Withdraw before ${fmtDate(Math.floor(new Date(`${unlockDate}T00:00:00`).getTime() / 1000))} and a 2% fee applies. On or after that date, you withdraw everything free, even if you have not reached your target.`
                : targetAmt
                  ? 'With no unlock date, a 2% fee applies until your balance reaches the target. After that, you withdraw free.'
                  : 'With no date and no target, there is no fee. Add a date or a target to commit to your goal.'}
            </p>
          </div>
          <button
            onClick={() => void handleCreate()}
            disabled={!goalName.trim() || !isConnected || busy === 'create'}
            className="w-full py-3 rounded-xl font-semibold text-white flex items-center justify-center gap-2"
            style={{ background: !goalName.trim() || !isConnected ? '#94a3b8' : 'linear-gradient(135deg,#16a34a,#15803d)' }}
          >
            {busy === 'create' ? <><Loader2 size={18} className="animate-spin" /> Creating…</> : <><PiggyBank size={18} /> Create goal</>}
          </button>
        </div>
      )}

      {isConnected && ids.length > 0 && (
        <div className="space-y-3">
          {ids.map(id => (
            <VaultRow key={String(id)} vaultId={id} busy={busy} toInr={toInr} onDeposit={handleDeposit} onWithdraw={handleWithdraw} />
          ))}
        </div>
      )}
      {isConnected && ids.length === 0 && !showCreate && (
        <div className="rounded-2xl p-8 text-center" style={card}>
          <PiggyBank size={40} className="mx-auto mb-3" style={{ color: '#2563eb' }} />
          <p className="font-semibold" style={{ color: '#0f1c35' }}>No savings goals yet</p>
          <p className="text-sm mt-1" style={{ color: '#6b7c99' }}>Create a goal to start saving in USDC</p>
        </div>
      )}
      {!isConnected && (
        <div className="rounded-2xl p-6 text-center" style={card}>
          <p className="text-sm" style={{ color: '#6b7c99' }}>Connect your wallet to see your savings goals.</p>
        </div>
      )}
      {lastTx && (
        <a href={`${EXPLORER}/tx/${lastTx}`} target="_blank" rel="noreferrer" className="flex items-center gap-2 text-xs justify-center" style={{ color: '#2563eb' }}>
          <ExternalLink size={12} /> View last transaction
        </a>
      )}
    </div>
  )
}

interface RowProps {
  vaultId: bigint
  busy: string
  toInr: (u: string | number) => string
  onDeposit: (vaultId: bigint, amount: string) => Promise<boolean>
  onWithdraw: (vaultId: bigint) => Promise<void>
}

function VaultRow({ vaultId, busy, toInr, onDeposit, onWithdraw }: RowProps) {
  const [amount, setAmount] = useState('')
  const { data } = useReadContract({ address: VAULT, abi: BACHAT_VAULT_V2_ABI, functionName: 'getVault', args: [vaultId], chainId: ARC_CHAIN_ID, query: { refetchInterval: 20_000 } })
  const { data: preview } = useReadContract({ address: VAULT, abi: BACHAT_VAULT_V2_ABI, functionName: 'previewWithdraw', args: [vaultId], chainId: ARC_CHAIN_ID, query: { refetchInterval: 20_000 } })

  if (!data) return null
  const vault = data as { owner: string; goalName: string; targetAmount: bigint; unlockTime: bigint; balance: bigint; withdrawn: boolean }
  const [payout, fee, early] = (preview) ?? [0n, 0n, false]
  const balance = fmt(vault.balance)
  const target = vault.targetAmount > 0n ? fmt(vault.targetAmount) : null
  const progress = target && parseFloat(target) > 0 ? Math.min(100, (parseFloat(balance) / parseFloat(target)) * 100) : null
  const myBusy = busy.endsWith(`-${vaultId}`)

  if (vault.withdrawn) {
    return (
      <div className="flex items-center gap-3 p-3 rounded-xl opacity-60" style={card}>
        <CheckCircle2 size={18} style={{ color: '#16a34a' }} />
        <div>
          <p className="text-sm font-semibold" style={{ color: '#0f1c35' }}>#{String(vaultId)} {vault.goalName}</p>
          <p className="text-xs" style={{ color: '#6b7c99' }}>Withdrawn</p>
        </div>
      </div>
    )
  }

  const reason = vault.unlockTime > 0n
    ? `before your unlock date (${fmtDate(Number(vault.unlockTime))})`
    : 'before your balance reaches the target'

  return (
    <div className="p-4 rounded-2xl space-y-3" style={card}>
      <div className="flex items-start justify-between">
        <div>
          <p className="text-sm font-bold" style={{ color: '#0f1c35' }}>#{String(vaultId)} {vault.goalName}</p>
          <p className="text-xs" style={{ color: '#6b7c99' }}>
            ${balance} USDC{target ? ` of $${target}` : ''}{toInr(balance) ? ` · ${toInr(balance)}` : ''}
          </p>
          {vault.unlockTime > 0n && <p className="text-xs" style={{ color: '#6b7c99' }}>Unlock date: {fmtDate(Number(vault.unlockTime))}</p>}
        </div>
        {early ? <Lock size={18} style={{ color: '#d97706' }} /> : <Unlock size={18} style={{ color: '#16a34a' }} />}
      </div>

      {progress !== null && (
        <div className="w-full h-2 rounded-full overflow-hidden" style={{ background: 'rgba(0,0,0,0.08)' }}>
          <div className="h-full rounded-full transition-all" style={{ width: `${progress}%`, background: early ? '#2563eb' : '#16a34a' }} />
        </div>
      )}

      {/* Add money */}
      <div className="flex gap-2">
        <input
          className="flex-1 min-w-0 rounded-xl px-3 py-2 text-sm outline-none"
          style={field}
          placeholder="Add USDC"
          type="number"
          inputMode="decimal"
          min="0"
          value={amount}
          onChange={e => setAmount(e.target.value)}
        />
        <button
          onClick={() => void onDeposit(vaultId, amount).then(ok => { if (ok) setAmount('') })}
          disabled={!amount || parseFloat(amount) <= 0 || !!busy}
          className="px-4 rounded-xl text-sm font-semibold text-white flex items-center gap-1.5"
          style={{ background: !amount || parseFloat(amount) <= 0 || busy ? '#94a3b8' : 'linear-gradient(135deg,#2563eb,#1d4ed8)' }}
        >
          {busy === `deposit-${vaultId}` ? <Loader2 size={14} className="animate-spin" /> : <><ArrowDownToLine size={14} /> Add</>}
        </button>
      </div>

      {/* Exact withdrawal preview from the contract */}
      {vault.balance > 0n && (
        early ? (
          <p className="text-xs" style={{ color: '#b45309' }}>
            Withdrawing now {reason}: you receive ${fmt(payout)}, fee ${fmt(fee)} (2%).
          </p>
        ) : (
          <p className="text-xs" style={{ color: '#15803d' }}>Free to withdraw: you receive all ${fmt(payout)}, no fee.</p>
        )
      )}
      <button
        onClick={() => void onWithdraw(vaultId)}
        disabled={!!busy || vault.balance === 0n}
        className="w-full py-2.5 rounded-xl text-sm font-semibold text-white flex items-center justify-center gap-2"
        style={{ background: vault.balance === 0n || busy ? '#94a3b8' : early ? 'linear-gradient(135deg,#d97706,#b45309)' : 'linear-gradient(135deg,#16a34a,#15803d)' }}
      >
        {myBusy && busy.startsWith('withdraw') ? <Loader2 size={14} className="animate-spin" /> : early ? <><AlertTriangle size={14} /> Withdraw early (2% fee)</> : <><CheckCircle2 size={14} /> Withdraw (no fee)</>}
      </button>
    </div>
  )
}
