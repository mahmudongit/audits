# Thunder Loan — audit evidence

| | |
|---|---|
| Protocol | Thunder Loan (Cyfrin practice track) |
| Scope | `ThunderLoan`, `AssetToken`, `OracleUpgradeable` (v1 + upgraded v2), `flashloan`, `deposit`, `redeem`, `updateExchangeRate`, `setAllowedToken` |
| Solidity | 0.8.20, OpenZeppelin 4.9.3 + upgradeable |
| Engine | Cyfrin codehawks-style training audit, with a post-mortem against the official answer key |
| Findings | 5 reports + post-mortem learning notes |
| Evidence | 14/14 PoC tests pass against unpatched sources |

See the findings index table in the [main README](../../README.md).

## Findings and evidence

| Report | Severity | PoC (all PASS) |
|---|---|---|
| [01 — Exchange-rate fee crediting mints phantom LP claims → full vault drain (v1) / systemic insolvency (v2)](reports/report_01_critical_exchange_rate_phantom_claims.md) | Critical | `PocFeeAccountingDrift`, `PocHonestDepositInsolvency`, `PocV1DepositSteal` |
| [02 — Upgrade storage-slot collision → `s_flashLoanFee` reads stale `1e18` → 100% flash-loan fee](reports/report_02_upgrade_slot_collision.md) | High | `PocUpgradeSlotCollision` |
| [03 — Integer-truncation `fee==0` flash-loan "DoS"](reports/report_03_exchange_rate_truncation_dos.md) | High → **Invalid** (see retro: severity inflation; the mechanism is the real Low-grade issue) | `PocExchangeRateDoS` |
| [04 — Oracle spot-price manipulation → fee collapses → near-free flash loans / fee-DoS](reports/report_04_oracle_spot_manipulation.md) | High | `PocOracleFeeManipulation` |
| [05 — Token delisting permanently locks LP principal](reports/report_05_delist_orphans_lp_vault.md) | Medium | `PocSetAllowedTokenFundLock` |

### Post-mortem (answer-key findings, re-validated with PoCs)

| Key finding | PoC (all PASS) | Why it was missed |
|---|---|---|
| H-03 — fee wrong for non-standard-decimal tokens (only correct at P==1e18) | `PocFeeDenominationLowDecimals` | Both test tokens were 18dp; the closed form `fee == 0.003·amount·P/1e18` was never re-derived against the supported-assets matrix. |
| H-04 — repay flash loan via `deposit()` drains vault with no manipulation | `PocFlashLoanRepayViaDeposit` | Reasoning alone declared the path impossible; it was never executed. |
| M-03 — fee-on-transfer deposit breaks accounting (listed assets) | `PocFeeOnTransferDeposit` | "Tokens are standard" assumption, contradicting the README's support set. |
| L-01 — `getCalculatedFee` truncates to 0 | `PocExchangeRateDoS` | Found, but rated by pattern name ("DoS") instead of measured economic band. |

Full details: [missedvulnerabilities.md](missedvulnerabilities.md), [audit_retro.md](audit_retro.md),
[rejected_findings.md](reports/rejected_findings.md) (validated non-findings log). Slither trace:
[slither_out.txt](slither_out.txt); scope map: [scope.txt](scope.txt).

## Run the evidence

```bash
cd evidence
forge build
forge test --match-path "test/poc/*"   # 14 tests, all PASS
```

## Reproducibility

- `evidence/` is a self-contained Foundry project: `src/`, `test/poc/`, `test/mocks/`,
  `foundry.toml`, and vendored `lib/` (forge-std, OZ 4.9.3, OZ-upgradeable) — no network needed.
- PoCs reproduce findings against the **original, unpatched** `src/protocol` + `src/upgradedProtocol`.

## Learning notes

This audit is a worked example of the methodology's severity-calibration rule: the same
mechanism (`getCalculatedFee` truncation) is worth **Low** when its reverting band is
economically negligible, and the fee-denomination bug (H-03) is worth **High** because a
realistic listed asset (USDT, P≈1e30) makes fees exceed the principal. See `audit_retro.md`.