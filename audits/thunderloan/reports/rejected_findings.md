# Rejected / Non-findings (validator log)

Candidates screened out by the 6-gate / So-What drill. Kept so we don't re-find them.

## 1. Flashloan reentrancy via `functionCall` (Slither `reentrancy-balance`)
- **Gate failed: 3 (no attacker-funded economic impact)**
- A malicious receiver can re-enter `flashloan`/`repay`/`deposit`/`redeem` for the SAME token during
  the callback (no `nonReentrant`). But `flashloan` checks absolute balances at the end
  (`endingBalance >= startingBalance + fee`) and ANY violation reverts the entire tx (atomic).
  - nested `flashloan`: balance-capped by `amount <= startingBalance`; repayment checked per level → revert cascades.
  - `redeem` during callback: drains backing → endingBalance short → reverts (self-DoS only).
  - `deposit` during callback: adds backing → no violation; no theft.
  - `repay` by third party: only closes balance; can't skip fee, can't steal.
- Verdict: not exploitable; reentrancy-balance hits are static-detector noise from the flash-callback pattern.

## 2. Direct donation to AssetToken inflates exchange rate
- **Gate failed: 3 (no attacker gain)**
- Sending underlying directly to the AssetToken raises the backing balance without minting shares.
  LPs' claims stay; backing rises → rate *could* be argued to underpay; but redeeming takes the
  donated tokens out, so LPs gain, attacker gains nothing. No theft, no grief beyond altruism.
- Note: it does NOT move `updateExchangeRate` (strictly supply/rate based), so no rate inflation.

## 3. Anybody can `repay()` during an active flash loan
- **Gate failed: 3 (no attacker gain)**
- `repay(token, amount)` is public and only requires `s_currentlyFlashLoaning[token]`. A third party
  could donate tokens to satisfy the borrower's balance — benefiting the borrower, not the caller.
  Can't be used to skip `amount+fee` or to front-run-steal (all-or-nothing atomic check).

## 4. `setAllowedToken` delete + re-add
- **PROMOTED to report_05** (empirically confirmed fund-lock). Initial screen said "owner-only, within
  documented privilege, no escalation"; final sweep proved the delisted vault is permanently unreachable
  (orphaned contract retains the balance, `redeem` only resolves through the current mapping, re-allow forks a
  new empty vault). Filed as Medium with an explicit trusted-actor caveat.

## 5. `redeem` rounding-down dust (mint/redeem asymmetry)
- **Gate failed: 4/3 (dust only; no attacker)** — rounds down at redeem; at worst a few wei per op.
  Subsumed by report_03 discussion; not independently material.

## 6. Oracle `getPool(token)` -> address(0) call reverts
- **Gate failed: 3** — no economic gain; reverting is intended behavior for unlisted tokens.

## 7. `flashloan(amount = 0)` — no `revertIfZero` on flashloan
- **Gate failed: 3/1 (no exploit, self-defeating)**
- `flashloan(token, 0)`: `getCalculatedFee(token, 0) == 0` -> `updateExchangeRate(0)` reverts, so the call
  always bounces (probe `FinalAuditProbe.test_probe_B_flashloan_zero` PASS). No balance loss, no grief vector.

## 8. Empty-pool flash loan / first-deposit div-by-zero
- **Gate failed: 3/1 (unreachable, no exploit)**
- With `startingBalance == 0`, `flashloan(..., amount>0)` reverts `NotEnoughTokenBalance` before the rate step;
  `amount == 0` reverts via the `updateExchangeRate(0)` path (item 7). v1 `deposit` mints **before** calling
  `updateExchangeRate`, so `totalSupply() == 0` at the div-by-zero line is unreachable (probe
  `test_probe_D_empty_pool_flashloan_reverts` PASS). The first-deposit `panic(0x12)` is not attacker-reachable.