# ChitFundV2 design doc

## 1. Metadata
- Status: Draft, awaiting owner confirmation
- Author: BachatPay
- Target chain: Arc mainnet (chain ID 5042), USDC ERC-20 interface `0x3600000000000000000000000000000000000000` (6 decimals)
- Language: Solidity ^0.8.20, Foundry. OpenZeppelin `IERC20`, `SafeERC20`, `ReentrancyGuard`
- Replaces: ChitFund v1 at `0x18129a7d1F97e4BDda369AF67925e63B01536bF9` (v1 stays live and untouched)
- Review tracker: [ ] Design (owner) [ ] Security (internal review + Slither) [ ] Independent audit (not done, planned)
- Sibling doc: `BachatVaultV2-design.md` (separate contract, no shared state)

## 2. Action items (living)
- None yet.

## 3. Goals and non-goals
Goals
- A member who takes the pot early cannot walk away with the group's money without losing a pre-locked deposit.
- Every member sees the exact rules (members, order, installment, deposit) before locking any money.
- No admin, owner, pause or upgrade key. Nobody can touch member funds except the member (claim, refund).
- Fix v1 weakness: v1 `skipDeadlinedRound` marked unpaid members as paid with no money behind it.

Non-goals
- No legal enforcement, KYC or credit scoring (offchain, owner and lawyer decision).
- No bidding or lottery for the pot order (order is the member list order, as in v1).
- No interest or yield on deposits.
- Not a guarantee against losses when the deposit is smaller than the installments still owed (see section 16).

## 4. Requirements
Functional
1. Creator opens a fund with name, installment `C`, member list (2 to 20 unique), round duration, and `depositRounds` `K` (1 to N).
2. Each member joins by locking a deposit of `K x C`. The fund starts only when every member has joined.
3. Each round every member pays `C`. When all have paid or been covered, the round's pot goes to that round's member (slot order).
4. After a round deadline, anyone can settle: each unpaid member's deposit pays their `C` automatically.
5. Deposits left over are refundable to each member when the fund completes or is cancelled.

Security (each is a test)
- S1: Contract USDC balance is always >= sum(deposits) + sum(unreleased round pots) + sum(pending claims).
- S2: A member can never receive more than their share of a round pot, and never claim twice.
- S3: No address can withdraw another member's deposit or claim.
- S4: No function lets any address change rules, members or order after the fund starts.
- S5: A round is never disbursed twice and the fund never moves past its last round.
- S6: A blocklisted or reverting recipient can only block their own claim, never anyone else's.

## 5. Terminology and actors
- Installment (`C`): USDC each member pays every round.
- Round: one cycle. Number of rounds = number of members `N`. Member at slot `r` receives round `r`'s pot.
- Deposit: `K x C` locked per member at join. Covers up to `K` missed installments, refundable at the end.
- Covered: an installment paid from the member's deposit instead of their wallet.

| Actor | Trust | Can do |
| --- | --- | --- |
| Creator | untrusted | Creates fund and member list. Cancel before start. Nothing after start. |
| Member | untrusted | Join, contribute, claim, withdraw own deposit |
| Anyone | untrusted | Settle a late round, disburse a full round, cancel a stale forming fund |
| USDC contract | trusted | ERC-20 transfers (blocklist can block one address) |

No owner. No operator. No upgrade authority.

## 6. Language and runtime
Solidity 0.8.x (checked math). EVM target follows the project `foundry.toml`. Not upgradeable, no delegatecall.

## 7. Transaction and execution model
Every call is atomic. State changes happen before token transfers (checks, effects, interactions). Functions that call the token use `nonReentrant`. Loops are bounded by `N <= 20`.

## 8. Standards
ERC-20 (USDC) via `SafeERC20`. Contributions measure the balance delta received, as in v1.

## 9. Architecture and flow of funds
```mermaid
sequenceDiagram
  participant C as Creator
  participant M as Members
  participant F as ChitFundV2
  C->>F: createFund(name, C, members, duration, K)
  M->>F: join (lock K x C)
  Note over F: last join starts round 1
  M->>F: contribute (pay C)
  F-->>M: pot to this round's member (pendingClaims)
  Note over F: deadline passed and someone unpaid
  M->>F: settleRound (deposit pays unpaid C)
  M->>F: claim / withdrawDeposit
```
| Step | Funds move | Invariant |
| --- | --- | --- |
| join | member wallet -> contract (K x C) | deposit[m] = K x C |
| contribute | member wallet -> contract (C) | roundReceived += C |
| settleRound | deposit[m] -> roundReceived (min(C, deposit)) | deposit never negative |
| disburse | roundReceived -> pendingClaims[recipient] | each round once |
| claim | contract -> member | pendingClaims zeroed first |
| withdrawDeposit | contract -> member | only when fund over |

Resting invariant: contract balance equals deposits plus unreleased pots plus pending claims.

## 10. Contract design
Roles: none. `creator` is stored per fund and may only call `cancelFund` before start.

Storage
- `totalFunds` (uint256)
- `Fund { creator, name, installment, depositRounds, currentRound, totalRounds, roundDuration, roundDeadline, joinDeadline, joinedCount, state (Forming|Active|Completed|Cancelled), members[] }`
- `deposit[fundId][member]` (uint256), `joined[fundId][member]` (bool)
- `paid[fundId][round][member]` (bool: paid or covered)
- `roundReceived[fundId][round]` (uint256)
- `pendingClaims[address]` (uint256)
- Constants: `MAX_MEMBERS = 20`, `MIN_ROUND_DURATION = 1 hours`, `JOIN_WINDOW = 7 days`

Writes
| Function | Caller | Does | Events | Reverts |
| --- | --- | --- | --- | --- |
| createFund(name, C, members, duration, K) | anyone | stores fund in Forming | FundCreated | members <2 or >20, duplicate/zero member, C=0, K=0 or K>N, duration<min |
| joinFund(id) | listed member | pulls K x C, marks joined, starts fund if last | Joined, FundStarted | not Forming, not listed, already joined, window over |
| contribute(id) | member | pulls C for current round | Contributed | not Active, not member, already paid |
| settleRound(id) | anyone | after deadline: covers unpaid from deposits, then disburses | DepositCovered, Disbursed | not Active, before deadline |
| disburse(id) | anyone | if all paid: pot to recipient, next round | Disbursed, FundCompleted | not Active, round not complete |
| claim() | anyone | sends caller's pending claim | Claimed | none (no-op at zero) |
| cancelFund(id) | creator, or anyone after join window | Forming only; ends fund | FundCancelled | not Forming, not allowed yet |
| withdrawDeposit(id) | member | Completed or Cancelled: returns remaining deposit | DepositWithdrawn | fund not over, nothing to withdraw |

Reads: `getFund`, `hasPaid`, `depositOf`, `isRoundComplete`, `requiredDeposit(id)`, `pendingClaims`.

Pseudocode for `settleRound`
```
require Active and now > roundDeadline
for each member m: if !paid[r][m]:
   cover = min(C, deposit[m]); deposit[m] -= cover
   roundReceived[r] += cover; paid[r][m] = true
   emit DepositCovered(id, r, m, cover)
_disburse(id)   // recipient gets roundReceived[r], possibly short if a deposit ran out
```

## 11. Specification tables
N/A: no external baseline spec beyond ERC-20.

## 12. Deployment
Constructor takes the USDC address only. Deployed by the BachatPay owner from their own wallet (Remix + MetaMask). Mainnet notice and checks are given at deploy time, not in this doc. No role is set at genesis because there are no roles.

## 13. Upgradeability
None. Migration story: new address, v1 keeps running for existing funds, app shows both. Bug found later means a v3 at a new address, not a patch.

## 14. Key management
No keys hold any power over funds. N/A signing (no signatures).

## 15. Security considerations
| Vulnerability | Applicable | Mitigation |
| --- | --- | --- |
| Reentrancy | Yes (token calls) | CEI plus `nonReentrant` |
| Access control | Yes | Only creator cancel (Forming); everything else keyed to `msg.sender` |
| Overflow | Checked | No `unchecked` blocks |
| Unchecked external call | Yes | `SafeERC20` |
| Fee-on-transfer | Low (USDC) | Balance-delta accounting kept from v1 |
| Signature replay | N/A | No signatures |
| Front-running | Low | Order is fixed; settle/disburse have the same outcome whoever calls |
| Oracle / flash-loan | N/A | No prices |
| Denial of service | Yes | Pull payments; loops <= 20; blocklisted user blocks only self |
| Delegatecall / proxy | N/A | Not upgradeable |
| Timestamp | Yes | Used only for deadlines (hours to days); miner drift is irrelevant |
| Approval persistence | Yes | App approves exact amounts |
| Centralization | Low | No owner or admin |

## 16. Trust model and threat analysis
- Creator key compromised: can only cancel a Forming fund (members refund themselves). Max damage: nuisance.
- Dishonest creator: controls the roster and order. Can include accounts they control (sybils) and put them first. Deposits `K x C` per fake member are the only price. If `K` is small, an attacker can profit. Rule for the app: show roster, order, `K` before anyone joins, and recommend `K = N` for strangers.
- Defaulting member after taking the pot: loss to the group is at most `(owed rounds - K) x C`, zero when `K >= rounds still owed`.
- Defaulting member before their turn: their deposit pays their installments until empty. After that the round's recipient receives a short pot. Loss per defaulter is bounded by `(N - K) x C`.
- USDC blocklist or issuer pause: can freeze affected addresses. Out of our control; documented.

## 17. Emergency response
No pause and no rescue function by design (no one holds that power). If a bug is found: stop creating new funds in the app, point users to a fixed version at a new address, and let existing funds run to completion.

## 18. Failure scenarios
- Nobody joins in 7 days: anyone cancels, each joined member withdraws their deposit.
- One member never pays and deposit is used up: pot is short for later recipients, loss bounded as in section 16. Funds are never stuck.
- Recipient's address is blocklisted: their claim reverts, the pot stays in `pendingClaims`, other members are unaffected.
- Disburse called twice: second call reverts (`round already disbursed`).

## 19. Priorities and tradeoffs
| Decision | Tradeoff | Rationale |
| --- | --- | --- |
| One deposit of `K` installments for everyone | Simple and testable, not slot-weighted | Slot-based collateral is complex and hard to explain to users |
| Considered: hold back future dues from the early recipient's pot | Early recipient gets almost no early cash, product loses its point | Rejected |
| Considered: auction/bidding for early pots | Reserve covers defaults but is complex | Deferred to a later version |
| `K = N` gives full protection | Locks the whole fund per member; behaves like forced saving, not credit | Recommended for strangers. Lower `K` only for people who trust each other |
| No owner or pause | Cannot freeze a bug | Strongest "nobody can touch your money" claim |

## 20. Testing
Foundry unit, fuzz and invariant tests. Cover: join/start, full round, late round covered by deposit, deposit exhausted, cancel paths, double disburse, double claim, blocklisted recipient (mock), completion refund. Invariant: S1 across random action sequences. Static analysis with Slither. Run: `forge test`.

## 21. Third-party libraries
OpenZeppelin Contracts (already a dependency): `SafeERC20`, `ReentrancyGuard`, `IERC20`.

## 22. Monitoring
Watch `DepositCovered` (a member missed a payment), `FundCancelled`, and `Claimed`. Frontend shows these live.

## 23. Stakeholders
Owner (rules), security review (internal tools, then an independent audit when funded), a lawyer for registration and KYC questions.

## 26. Worked example
Three friends, `C = 10 USDC`, `K = 3`. Each locks 30 USDC. Round 1: A and B pay 10, C does not. Deadline passes, anyone calls `settleRound`: C's deposit pays 10 (deposit left 20). Pot of 30 goes to A. Rounds 2 and 3 run the same. At the end each withdraws what is left of their deposit.
