# BachatVaultV2 design doc

## 1. Metadata
- Status: Draft, awaiting owner confirmation
- Target chain: Arc mainnet (5042), USDC ERC-20 interface `0x3600000000000000000000000000000000000000`
- Language: Solidity ^0.8.20, Foundry, OpenZeppelin `SafeERC20`, `ReentrancyGuard`
- Replaces: BachatVault v1 at `0x268c18C0367b1Bafc81C53f3C3EBA81C321ec130` (stays live)
- Sibling: `ChitFundV2-design.md` (no shared state; terminology of USDC and pull payments is defined there)
- Review tracker: [ ] Design (owner) [ ] Security (internal review + Slither) [ ] Independent audit (planned, not done)

## 2. Action items (living)
- None yet.

## 3. Goals and non-goals
Goals
- Fee applies only when someone withdraws early. A saver who simply did not reach the target by the unlock date pays nothing (feedback from the Circle Alliance call).
- Savers see the exact fee before withdrawing.
- No owner can redirect fees after deploy, and no one can block a saver's withdrawal.

Non-goals: interest or yield, partial withdrawals, upgradeability, penalties paid to anyone but the fee recipient.

## 4. Requirements
Functional
1. Anyone creates a vault: goal name, optional target amount, optional unlock time.
2. Anyone can deposit USDC into a vault. Only the vault owner can withdraw.
3. Withdraw fee (2%) applies only when the withdrawal is early, defined below.
4. A fee recipient set at deploy can claim accrued fees.

Early withdrawal rule
- If `unlockTime != 0`: early means `now < unlockTime`. After the unlock time there is no fee, whether or not the target was reached.
- If `unlockTime == 0` and `targetAmount != 0`: early means `balance < targetAmount`.
- If both are 0: never early (no fee).

Security requirements (tests)
- S1: Only the vault owner can withdraw their vault. Only once.
- S2: Payout + fee equals the vault balance exactly.
- S3: The fee is never charged after the unlock time has passed.
- S4: Withdrawal never depends on the fee recipient's address working (fees accrue and are pulled).
- S5: Contract USDC balance >= sum(vault balances) + accrued fees.

## 5. Actors
| Actor | Trust | Can do |
| --- | --- | --- |
| Vault owner | untrusted | Create, deposit, withdraw own vault |
| Anyone | untrusted | Deposit into any open vault (gift) |
| Fee recipient (immutable address) | semi-trusted | Claim accrued fees only |

No owner role, no setter, no pause, no upgrade.

## 6 to 8. Language, execution, standards
Same as ChitFundV2: Solidity 0.8.x, atomic calls, CEI plus `nonReentrant`, USDC through `SafeERC20`, balance-delta accounting on deposit.

## 9. Flow of funds
| Step | Funds move | Invariant |
| --- | --- | --- |
| deposit | wallet -> contract | vault.balance += received |
| withdraw (no fee) | contract -> owner (full balance) | vault.balance = 0, withdrawn = true |
| withdraw (early) | contract -> owner (98%), 2% -> `accruedFees` | payout + fee = balance |
| claimFees | contract -> fee recipient | `accruedFees` zeroed first |

## 10. Contract design
Storage: `usdc` (immutable), `feeRecipient` (immutable), `FEE_BPS = 200` (constant), `totalVaults`, `accruedFees`, `vaults[id] { owner, goalName, targetAmount, unlockTime, balance, withdrawn }`, `userVaults[address] -> ids`.

| Function | Caller | Does | Events | Reverts |
| --- | --- | --- | --- | --- |
| createVault(goalName, target, unlock) | anyone | new vault | VaultCreated | none |
| deposit(id, amount) | anyone | pulls USDC | Deposited | zero amount, invalid id, already withdrawn |
| withdraw(id) | vault owner | pays owner, accrues fee if early | Withdrawn(id, payout, fee) | invalid id, not owner, already withdrawn |
| claimFees() | fee recipient | pays accrued fees | FeesClaimed | not recipient, nothing accrued |
| previewWithdraw(id) (view) | anyone | returns (payout, fee, isEarly) | none | invalid id |

Differences from v1: fee rule above; fee recipient immutable (v1 owner could change it); fees accrue and are pulled (v1 pushed them with a fallback); a wrong-id deposit reverts with a clear error instead of reusing `ZeroAmount`.

## 11 to 14. N/A
No spec tables. Deploy: constructor `(usdc, feeRecipient)`, deployed by the owner from their own wallet (mainnet notice given at that step). Not upgradeable; migration is a new address and the app shows v1 and v2 vaults together. No keys hold powers.

## 15. Security considerations
Reentrancy: CEI plus `nonReentrant`. Access: only vault owner withdraws. Fee-on-transfer: balance-delta kept. Timestamp: used only for the unlock time. DoS: pull fees mean a blocklisted fee recipient cannot block withdrawals. Centralization: none, the only privileged address can only collect fees. Overflow: checked math.

## 16. Trust model
- Fee recipient key compromised: attacker collects fees only. Max damage: already-accrued 2% fees.
- Self-defined goals: a saver can set no target and no unlock time, so they pay no fee ever. That is intended, the fee is a commitment device the saver chooses.
- USDC blocklist: freezes only the affected address.

## 17 to 18. Emergency and failures
No pause. If a bug is found, stop creating vaults in the app and let users withdraw. If the fee recipient cannot claim, fees stay in the contract and users are unaffected.

## 19. Tradeoffs
| Decision | Tradeoff | Rationale |
| --- | --- | --- |
| Fee only when early | Some savers may withdraw right after unlock without reaching target | Matches reviewer feedback and is fair |
| Immutable fee recipient | Cannot fix a lost key | Removes the owner's power to redirect fees |
| Pull-based fees | Extra claim call | Withdrawals never fail because of the recipient |

## 20. Testing
Foundry unit and fuzz tests. Cover: no fee after unlock without target, fee before unlock, no-date vaults, both-zero vaults, exact payout plus fee equals balance (fuzz), double withdraw, wrong owner, fee claim access, deposit to withdrawn vault. Invariant S5. Slither. Run: `forge test`.

## 21 to 26. Libraries, monitoring, stakeholders
OpenZeppelin (already a dependency). Monitor `Withdrawn` with a fee greater than 0 and `FeesClaimed`. Stakeholder: owner.
