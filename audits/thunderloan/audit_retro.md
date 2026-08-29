# Audit Retrospective — ai-thunder-loan training audit

Date: 2026-08-29 · Contest: ThunderLoan v1 (Cyfrin answer-key benchmark), upgrade-able to v2.

## 1. Result summary

Submissions: 5. **4 valid / 1 invalid.**

| Report | Finding | Verdict |
|---|---|---|
| 01 | Critical — phantom share claims arise from uncollected fee (incorrect bep20Math self-transfer) | Valid |
| 02 | High — UUPS upgrade slot collision between v1 and v2 `AssetToken` | Valid |
| 03 | High — integer truncation `fee==0` → flash loan DoS | **Invalid (over-rated)** — band is economically negligible; answer key: L-01 |
| 04 | High — oracle manipulation: uncollectable-extreme flash loan + pin oracle at 0 | Valid |
| 05 | Medium — `setAllowedToken(false)` permanently locks LP funds in the stranded `AssetToken` | Valid (trust-model caveat in report) |

Root cause of the single invalid: **severity inflation**, not a wrong mechanism. The same mechanism is real (L-01 "fee rounds to 0"); the DoS framing was rated by pattern-name instead of measured economic band.

## 2. Answer-key miss table

Findings the judge's answer key had that we did not submit (or under-rated), with the honest reason.

| Key item | Idea | Why we missed | Now fixed in |
|---|---|---|---|
| **H-03** fee incorrect for non-standard ERC20 (6/12-dec) | `getCalculatedFee = amount*P*3e15/1e36` only equals 0.3% at P==1e18 | Both test tokens are 18dp; the true relation `fee == 0.003*amount*P/1e18` only shows at real mixed-decimals pool layouts (USDT P~1e30). We eyeballed "0.3% of value" at 18dp and stopped. | PoC `PocFeeDenominationLowDecimals` (PASS: 1e12x bloom on USDT pool, ~0 on cheap pool); attacker-auditor § stated-percentage invariant; defi-logic-auditor Step 3b; exploit-intelligence invariant card |
| **H-04** repay flash loan via `deposit()` drains vault (v1, no manipulation) | Mint shares at stale rate then fee-revalue in one tx → no balance check ever contradicts it | Reasoning alone labeled the path "not possible" (thought it needed oracle manipulation to zero the rate, as in H-1). Never ran it. | PoC `PocFlashLoanRepayViaDeposit` (PASS: vault → 40 wei dust → attacker nets ~100k); attacker-auditor Step 2 balance-check evasion; finding-validator Step 0 profit-test-before-discard; exploit-intelligence card |
| **M-03** fee-on-transfer deposit breaks accounting (STA/PAXG in README support set) | Recorded `amount` vs landed `amount*(1-fee)` → claims > backing | Recon listed tokens but never produced the decimals/fee-on-transfer semantics matrix; "tokens are standard" assumption. | PoC `PocFeeOnTransferDeposit` (PASS: backing < claims, last redeemer permanently locked); contest-recon Step 5; defi-logic-auditor Step 3b |
| **L-01** `getCalculatedFee` can return 0 | Truncation → fee==0 → deposit/flashloan revert | We found it but mis-rated as High DoS (report_03 invalid). | Severity card `negligible-band-dos-is-low`; finding-validator economic-scale gate |
| **L-02** missing event on `updateFlashLoanFee` | — | Knack for reporting (minor). | (n/a — informational) |
| **L-03** precision loss in fee math | — | Minor QA. | (n/a) |

The disturbing part: H-03 is not exotic. It is the *default* outcome of any price-based fee formula when a protocol lists tokens of different decimals. The barrier was never code — it was that both a stated constant (0.3%) and a supported-asset list were never recomputed against each other.

## 3. R3 case study — the invalid finding (and the correct frame)

Mechanism (true, verified): `updateExchangeRate` (AssetToken.sol:80-91) sets `newExchangeRate = s_exchangeRate * (totalSupply() + fee) / totalSupply()` and reverts `AssetToken__ExhangeRateCanOnlyIncrease` when `newExchangeRate <= s_exchangeRate`. `getCalculatedFee` (ThunderLoan.sol:247-252) is pure integer truncation, so small/cheap loans produce `fee == 0` and **every** 0-fee `deposit`/`flashloan` reverts.

What we submitted: High — "flash loan DoS via fee truncation".
Why invalid: the reverting parameter band in amounts is economically negligible. Measured: the largest amount that still rounds to 0 fee is sub-cent for normal pools; no rational borrower's flash loan lives there. Judges invalidated with cause.

Correct frame (what the answer key scores): **L-01 Low — fee for small/cheap loans is 0**, an accounting edge, not a DoS with economic impact. Same mechanism, two very different severities, differing only in the value range hit. DoS severity = (reverting band in USD) × (realistic traffic in that band).

Guard introduced: **economic-scale gate** (finding-validator Step 4): before any DoS/liveness severity, compute the band and the USD blocked; sub-cent bands are QA/Low even when the mechanism's textbook name is "denial of service."

## 4. Evidence for the honest-deposit insolvency re-frame (R1)

R1 (phantom shares) was originally framed via a questionable bep20Math self-permutation. **A stronger, no-manipulation variant is proved**: `PocHonestDepositInsolvency.t.sol` (PASS) shows that with NORMAL deposits in a fee-on-transfer-free world, the protocol's rate mechanics (fee accrual on unclaimed flash-loan fees, no balance check at the boundary) let claims diverge from backing. Equivalent claim holds via the H-04 deposit-repay drain and v2's rate-bump on repay. The no-balance-check-at-boundary class, not the bep20Math quirk, is the core (valid, High).

## 5. Test-harness lesson (hit twice)

`vm.expectRevert()` is consumed by an external call made while *evaluating the arguments* of the call under test. Both `redeem(tokenA, asset.balanceOf(victim))` style argument evaluations and pre-`expectRevert` probe calls eat the expectation and make the test pass when it should fail. Fix: capture all values into locals **before** `vm.expectRevert()`. (PocFeeOnTransferDeposit and an earlier R2 variant both bit this.)

## 6. Skills changed

- `attacker-auditor` — Step 2 *balance-check evasion* sub-checklist (recorded-vs-real divergence per transfer edge; repay-as-deposit; fee-on-transfer); Step 3 *stated-percentage invariant* with closed-form sweep.
- `defi-logic-auditor` — Step 3b token-semantics matrix + bidirectional scale-sweep (P × amount grid).
- `finding-validator` — Step 0 profit-test-before-discard; Gate-6 *path vs surface* distinction; Step 4 economic-scale gate.
- `contest-recon` — Step 5: supported-asset list → token-semantics matrix as a pre-audit deliverable.
- `exploit-intelligence` — 4 new cards (H-04 pattern, M-03 pattern, H-03 pattern, negative severity template `negligible-band-dos-is-low`).
- NEW `hallucination-filter` — per-claim VERIFIED / UNVERIFIABLE / FALSE gate, with the four hot-spots (expected-value grounding, severity inflation, untested cross-function paths, answer-key over-fitting) drawn directly from this audit's misses.