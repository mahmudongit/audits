# ThunderLoan Audit — Notes & Recon

Contest: First Flight #3: Thunder Loan (Cyfrin) — Commit `e8ce05f5530ca965165d41547b289604f873fdf6`
Scope: `src/interfaces/*`, `src/protocol/{ThunderLoan,AssetToken,OracleUpgradeable}.sol`, `src/upgradedProtocol/ThunderLoanUpgraded.sol`
Known Issues: None. Solc 0.8.20. Chain: ETH. All standard ERC20 + the listed "non-standard" tokens.

## Protocol Model

- Flash-loan protocol (Aave/Compound inspired). LPs `deposit` underlying → get `AssetToken` shares.
- Exchange rate per AssetToken rises as flash-loan fees accrue. `flashloan` charges a **fee priced via live TSwapPool AMM spot oracle** (`OracleUpgradeable.getPriceInWeth`).
- Planned upgrade: `ThunderLoan` → `ThunderLoanUpgraded` (in scope).

## Roles / Trust Boundary

- **Owner**: `setAllowedToken` (enable new LP pools), `updateFlashLoanFee`, `_authorizeUpgrade`. Trusted but upgrade path is in scope.
- **Liquidity Provider**: `deposit`/`redeem`. Trusted to be rational; should never lose principal.
- **User**: `flashloan`/`repay`. **UNtrusted.**
- Oracle (TSwapPool AMM spot price): **UNtrusted input** — manipulable within a tx.

## Stated / Implied Invariants

1. Asset exchange rate should always increase (never decrease).
2. The protocol should never lose LP deposits; total LP value should only go up.
3. Flash loan must be repaid + fee within the same tx (else revert).
4. Fee must not be manipulable by borrower.

## In-Scope Architecture Notes (@ = check comments inline)

### ThunderLoan.sol (proxy: ERC1967 + UUPS)
- `deposit` (L147): mints `amount*PRECISION/exchangeRate` asset tokens, THEN `updateExchangeRate(fee)`, THEN `safeTransferFrom`. `// check: exchange rate update ordering vs transfer reentrancy; mint-then-fee order gives attacker 2-step manipulation window all dentro 1 tx`.
- `redeem` (L161): `amount*exchangeRate/PRECISION` → rounds down (LP dust loss); `// check: donation inflates exchangeRate → LP loss`.
- `flashloan` (L180): fee = `getCalculatedFee` = `amount * price / 1e18 * flashLoanFee / 1e18`. **`// check: price from live AMM spot = manipulable same-tx`** (H-1 candidate). Then `updateExchangeRate(fee)` BEFORE transferring loan → **`// check: fee==0 or supply==0 → updateExchangeRate reverts (DoS of flash loan)** (H-2 candidate).
- `// check: state machine — s_currentlyFlashLoaning set true, cleared only AFTER repayment check; `functionCall` (nonReentrant wrapper) blocks classic reentrancy, but `repay` is externally callable without amount bound → anyone can repay during flash loan?` (that's fine/helpful).
- `setAllowedToken` (L227) owner-only; can't re-add after delete (no zero-address re-add bug? deleting just removes mapping; re-add allowed). 

### AssetToken.sol
- `updateExchangeRate(fee)` (L80): `newRate = rate*(supply+fee)/supply`. **`// check: if fee==0 → newRate==old → revert `ExhangeRateCanOnlyIncrease` (DoS)**. If supply==0 → div-by-zero → panic. `// check: donation of underlying directly to AssetToken raises actual balance but NOT supply → those tokens can be drained by LPs on redeem (donation loss to LP, not exploit by third party, but inflates rate for LP benefit)`.
- `onlyThunderLoan` guards mint/burn/transferUnderlyingTo — solid.

### OracleUpgradeable.sol
- `getPriceInWeth` (L19): reads `IPoolFactory.getPool(token)` → `ITSwapPool.getPriceOfOnePoolTokenInWeth()`. **`// check: spot price from AMM, no TWAP → flash-manipulable. No check that pool exists (getPool returns 0 → call reverts)`**.

### ThunderLoanUpgraded.sol
- **`// §UPGRADE-SLOT-COLLISION: original had `s_feePrecision`@slot4 + `s_flashLoanFee`@slot5. Upgraded REMOVED s_feePrecision (now constant FEE_PRECISION), so `s_flashLoanFee` shifted into slot4 → reads stale value 1e18 post-upgrade → fee = 100% of borrow. `initialize` can't rerun. Only manual `updateFlashLoanFee` fixes.** (H-upgrade candidate)
- `deposit` no longer calls `updateExchangeRate` (fee accrual happens only on flashloan) → `// check: was this intentional? (fee not accrued on deposit in upgraded) — divergence between versions`.

## Confirmed Findings (PoC-validated)

### H3-UPGRADE [CONFIRMED H] `PocUpgradeSlotCollision.t.sol`
- Storage collision: v1 had `s_feePrecision`@slot4 + `s_flashLoanFee`@slot5. v2 removed `s_feePrecision` (constant now), shifting `s_flashLoanFee` into slot4 → reads stale `1e18` (the old fee precision). Post-upgrade `getFee()==1e18`, `getCalculatedFee` = 100% of borrow. `initialize` can't re-run. PoC passes (asserts the bug).

### H1-ORACLE [CONFIRMED H] `PocOracleFeeManipulation.t.sol`
- Same-tx swap of the token's AMM pool crushes `getPriceOfOnePoolTokenInWeth` → `getCalculatedFee` collapses >1000x (3e18 → <3e15) → attacker takes huge flash loans for ~nothing, LPs earn no fee. Oracle is live spot price, no TWAP/circuit-breaker, and manipulation is within one tx (flash-swap). PoC passes.

### H2-TRUNCATION-DOS [CONFIRMED M/DoS] `PocExchangeRateDoS.t.sol`
- `updateExchangeRate` = `rate*(supply+fee)/supply`. When fee << supply, truncation yields newRate==rate → reverts `ExhangeRateCanOnlyIncrease`. A legit 1-wei flash loan (fee=3wei against 100k token supply) reverts. Small borrows on large-supply pools are DoS'd. PoC passes.
- The `test_PoC_FeeZeroForSmallAmounts_CheapToken` variant (fee not exactly 0 but 2994 wei) → still reverts on any small borrow.

### H4-DEPOSIT-SELF-INFLATE [CONFIRMED C/H] `PocV1DepositSteal.t.sol`  ★ headline finding
- **Root cause**: `ThunderLoan.deposit()` (v1, L147-156) does:
  1. mints LP shares at **current** rate;
  2. then `updateExchangeRate(getCalculatedFee(token, amount))` — an **uncollected fee** whose size scales with the **manipulable oracle price**;
  3. then does the `transferFrom`.
  The depositor receives shares valued at the OLD rate, the rate then balloons by an unpaid fee, and they redeem at the NEW rate. In v2 the `updateExchangeRate` call was removed from `deposit` (divergence) — but v1 is live pre-upgrade; `ThunderLoan.sol` is in scope.
- **Attack**: pump pool price of tokenA (spot oracle, one tx) → deposit the just-bought tokens (rate explodes 4e18→2.15e22, ~5000x) → iteratively redeem at exploded rate → **vault left with 7,324 wei dust, attacker nets just over the entire LP deposit (exactly the victim's 100k)**. Vault fully drained.
- Log evidence: price 1e21→1.369e24; attackerDeposited 194.59k, attackerRedeemedOut 294.59k; backingBefore 100k, backingAfter 7324.
- Note: even an *honest* first deposit already inflates rate 4x (fee uncollected) at 1:1000 pool — the rate-inflation mechanism misfires on every deposit, but manipulation turns it into a full drain.
- Distinct from H1 (fee→0 free loans): different code path (deposit vs flashloan rate step), different impact (full LP-value theft vs lost LP revenue). Same oracle root cause.

### H5-FEE-ACCRUAL-DRIFT [CONFIRMED H/C] `PocFeeAccountingDrift.t.sol`  ★ second headline finding
- **Root cause**: `AssetToken.updateExchangeRate(fee)` sets `newRate = rate*(supply+fee)/supply`. This inflates total LP *claims* (`supply*rate`) by `rate*fee/1e18`, but the flashloan fee only adds `fee` units of backing to the vault. When `rate == 1e18` the two cancel; every fee accrued pushes rate above 1e18, so from then on each fee mints `rate*fee/1e18 - fee` of **phantom claims**. Since fees accumulate into the rate, the divergence compounds.
- **PoC numbers** (honest, fully-repaid flash loans, fixed price): after 50 × 50k loans on 100k backing: `claimsAfter50 = 7.89e42`, `backingAfter50 = 7.6e24` → claims exceed backing by ~5 orders of magnitude. There is no way to realize all claims; late redeemers get nothing / the vault reverts = **de facto insolvency with zero manipulation** at real prices.
- Linear vs rate-step: the fee is `amount*price*0.3%`; at `price=1000weth/token` it's 3× the loan, making this severe even for honest flow. H1 (oracle crush) makes the step arbitrarily large; H4 is the v1 deposit-side instance of the SAME numeric inflation — the fee (collected or not) is added to the rate *as if it were in asset-supply units*, causing claims vs backing to diverge.

### Reentrancy (probed, NOT exploitable for theft)
- `flashloan` uses `functionCall` with `s_currentlyFlashLoaning` set-true/clear-after-check; no `nonReentrant`, but nested flash loans re-check absolute `endingBalance >= startingBalance + fee` → any failure reverts the WHOLE tx. `repay` during a loan by a third party just closes the balance → no theft. `redeem`/`deposit` re-entered during callback either revert the loan (redeem: drains backing → endingBalance short) or add value (deposit: adds backing). So reentrancy = no separate attacker-funded bug.
- Invariant suite (v2, up-to-128k fuzz calls): `exchangeRate never decreases` ✓, `protocolNeverLosesValue` ✓, **`lpClaimsNeverExceedBacking` ✗ FAILED — claims exceeded backing (drift)**, matches H5. This is why the suite breaks on v2.

## Initial Findings Hypotheses (to PoC-validate)

1. [CONFIRMED → H1/H4] Oracle spot-price manipulation of flash-loan fee / deposit rate-step.
2. [CONFIRMED → H2] `updateExchangeRate` DoS on fee==0 / supply==0.
3. [CONFIRMED → H3] Upgrade storage-slot collision → 100% fee until manual fix.
4. [CONFIRMED → H4] `deposit` exchange-rate self-inflation → full LP vault drain (critical pre-upgrade).
5. [verify] Rounding/donation edge cases — lower value; covered under H2 family.
6. [DONE] Reentrancy probe → not exploitable (balance-checked in `flashloan`).
7. Invariant/fuzz suite (v2) → passes; supports "v2 is clean on conservation, v1 is not".

## Tooling / Environment

- Forge 1.7.1, Solc 0.8.20, deps installed (forge-std 1.16.2, OZ 4.9.3, OZ-upgradeable 4.9.3).
- Baseline: `forge test` → 9/9 pass.
- Slither 0.11.5 + Windows PATH fix (`;` separator for forge in slither's Python env).

## Report Index (see reports/)

1. **report_01 — [Critical]** Exchange-rate fee crediting mints phantom LP claims -> full vault drain
   (v1: `PocV1DepositSteal`), and accrued insolvency from honest fees alone (v2: `PocFeeAccountingDrift`;
   also caught by fuzz `invariant_lpClaimsNeverExceedBacking` FAIL). Root: `updateExchangeRate`
   credits fee as plain supply-units instead of backing; `getCalculatedFee` mis-prices weth-value as
   token-units; deposit calls it uncollected.
2. **report_04 — [High]** Oracle spot-price manipulation: fee collapse >1000x (near-free flash loans),
   fee->0 + DoS fallback, and the enabler feeding the report_01 drain. `PocOracleFeeManipulation`.
3. **report_02 — [High]** Upgrade storage-slot collision (`s_flashLoanFee` shifts into slot4, reads
   stale `1e18`) -> 100% fee post-upgrade. `PocUpgradeSlotCollision`.
4. **report_03 — [Medium]** `updateExchangeRate` truncation DoS: 0/tiny fees revert deposit+flashloan.
   `PocExchangeRateDoS`.
5. **report_05 — [Medium, trust-model caveat]** `setAllowedToken(false)` orphans the AssetToken vault ->
   LP principal permanently locked; re-allow forks an empty vault. Empirically confirmed
   (`PocSetAllowedTokenFundLock`). Final-sweep find #1.

## Final sweep (post-submission-prep) — last-line probes

- Re-read all 4 in-scope contracts + interfaces + deploy script (no upgrade script exists -> H3 mechanics
  stand). Added `FinalAuditProbe` + 2 new PoCs.
- NEW FINDING (report_05): delist locks LP funds forever. Confirmed.
- R1 strengthened: `PocHonestDepositInsolvency` proves the 4x-jump + insolvency needs NO manipulation on
  a `1 token = 1000 weth` pool (flashloan-free).
- Re-confirmed as non-findings: `flashloan(0)` reverts (self-defeating); empty-pool flashloan reverts
  cleanly (no reachable div0); reentrancy & donation & public-repay still not exploitable.

## Rejected / non-findings (validator)

- Reentrancy (Slither reentrancy-balance): NOT exploitable — ending-balance checks revert whole tx;
  `redeem`/`deposit` during callback either revert the loan or add backing. No attacker-funded vector.
- Donation-to-AssetToken: only benefits LPs (raises backing above claims); no third-party gain.
- `repay` callable by anyone during loan: merely closes balance; doesn't skip fees/principal.