# Smart Contract Audit Portfolio

Runnable evidence for three completed smart-contract audits. Every report is backed by a
green test suite that reproduces the finding against the *original, unpatched* code, with
dependency trees vendored so `forge test` works offline.

[![CI](https://img.shields.io/badge/CI-audit--evidence-blue)]()
![Snowman PoCs](https://img.shields.io/badge/Snowman%20PoCs-7%2F7-brightgreen)
![MyCut PoCs](https://img.shields.io/badge/MyCut%20PoCs-9%2F9-brightgreen)
![ThunderLoan PoCs](https://img.shields.io/badge/ThunderLoan%20PoCs-14%2F14-brightgreen)

> CI status badge: point `https://github.com/<owner>/contract-audits/actions/workflows/audit-evidence.yml/badge.svg` at the workflow once this repo is pushed.

| Protocol | Scope | Engine | Key findings | Evidence |
|---|---|---|---|---|
| Snowman Airdrop | `Snow`, `Snowman`, `SnowmanAirdrop` | CodeHawks-style | 1 Critical · 2 High · 3 Medium · 1 Low | [snowman](audits/snowman/) |
| MyCut | `ContestManager`, `Pot` | CodeHawks-style | 2 High · 3 Medium | [mycut](audits/mycut/) |
| Thunder Loan | `ThunderLoan`, `AssetToken`, `OracleUpgradeable` | Cyfrin practice track | 1 Critical · 2 High · 2 Medium (+ post-mortem) | [thunderloan](audits/thunderloan/) |

## Findings index

### Snowman Airdrop
| # | Severity | Finding | Report | PoC |
|---|---|---|---|---|
| 1 | Critical | `mintSnowman` has no access control — anyone mints unlimited NFTs | [01-critical.md](audits/snowman/submissions/01-critical-open-mint.md) | `test_critical_openMint` ✅ |
| 2 | High | `claimSnowman` never enforces a one-time claim | [02-high.md](audits/snowman/submissions/02-high-no-once-guard.md) | `test_high_noClaimOnceGuard` ✅ |
| 3 | High | EIP-712 signature replayable (no nonce/deadline) | [03-high.md](audits/snowman/submissions/03-high-replayable-signature.md) | `test_high_replayableSignature` ✅ |
| 4 | Medium | `buySnow` double-charges / silently keeps overpaid ETH | [04-medium.md](audits/snowman/submissions/04-medium-buysnow-double-charge.md) | `test_medium_buySnowDoubleCharge` ✅ |
| 5 | Medium | `s_earnTimer` global, not per-user → earn DoS | [05-medium.md](audits/snowman/submissions/05-medium-global-earn-cooldown.md) | `test_medium_globalEarnCooldown` ✅ |
| 6 | Medium | "Burned" Snow permanently locked in the airdrop | [06-medium.md](audits/snowman/submissions/06-medium-locked-snow.md) | `test_medium_lockedSnow` ✅ |
| 7 | Low | `MESSAGE_TYPEHASH` typo breaks external signers | [07-low.md](audits/snowman/submissions/07-low-typehash-typo.md) | `test_low_typehashTypo` ✅ |

### MyCut
| # | Severity | Finding | Report | PoC |
|---|---|---|---|---|
| 1 | High | Unbounded loop DoS | [HIGH-1.md](audits/mycut/reports/HIGH-1-unbounded-loop-dos.md) | ✅ |
| 2 | High | Wrong divisor → fund loss | [HIGH-2.md](audits/mycut/reports/HIGH-2-fund-loss-incorrect-divisor.md) | ✅ |
| 3 | Medium | Array length mismatch | [MED-1.md](audits/mycut/reports/MED-1-array-length-mismatch.md) | ✅ |
| 4 | Medium | Unchecked transfer return | [MED-2.md](audits/mycut/reports/MED-2-unchecked-transfer-return.md) | ✅ |
| 5 | Medium | Fee-on-transfer fee deductions | [MED-3.md](audits/mycut/reports/MED-3-fee-on-transfer.md) | ✅ |

### Thunder Loan
| # | Severity | Finding | Report | PoC |
|---|---|---|---|---|
| 1 | Critical | Exchange-rate fee crediting mints phantom LP claims → vault drain (v1) / insolvency (v2) | [report_01.md](audits/thunderloan/reports/report_01_critical_exchange_rate_phantom_claims.md) | ✅ |
| 2 | High | Upgrade storage-slot collision → 100% flash-loan fee | [report_02.md](audits/thunderloan/reports/report_02_upgrade_slot_collision.md) | ✅ |
| 3 | High→Invalid | Integer truncation "DoS" — mechanism real, severity inflated (answer key: Low) | [report_03.md](audits/thunderloan/reports/report_03_exchange_rate_truncation_dos.md) | ✅ |
| 4 | High | Oracle spot-price manipulation → near-free flash loans | [report_04.md](audits/thunderloan/reports/report_04_oracle_spot_manipulation.md) | ✅ |
| 5 | Medium | Token delisting permanently locks LP principal | [report_05.md](audits/thunderloan/reports/report_05_delist_orphans_lp_vault.md) | ✅ |

Post-mortem findings re-validated against the answer key are documented in
[missedvulnerabilities.md](audits/thunderloan/missedvulnerabilities.md) and
[audit_retro.md](audits/thunderloan/audit_retro.md) with runnable PoCs. The rejected /
non-findings validator log is in [rejected_findings.md](audits/thunderloan/reports/rejected_findings.md).

## Reproducibility

Each `audits/*/evidence/` is a self-contained Foundry project (sources, tests, vendored `lib/`).

```bash
cd audits/snowman/evidence    && forge test                # 7/7
cd audits/mycut/evidence      && forge test --match-path "test/poc/*"  # 9/9
cd audits/thunderloan/evidence && forge test --match-path "test/poc/*" # 14/14
```

CI mirrors these commands — see [.github/workflows/audit-evidence.yml](.github/workflows/audit-evidence.yml).

Notes on evidence integrity:
- All findings are reproduced against the **original, unpatched** contest sources.
- The Snowman PoC harness shipped with the contest was broken (`vm.prank` consumed by a
  fee staticcall; the value sender was never funded). The evidence copy applies a 3-line,
  assertion-preserving harness fix, documented in [snowman](audits/snowman/).
- MyCut invariant-property tests are **red by design**: they encode the locked-funds finding
  class and fail until the bug is fixed. The 9 PoCs are the green gate; CI runs the properties
  separately and expects them red.
- Thunder Loan folder doubles as a training post-mortem: answer-key findings are *not* backfilled
  into reports; they live in `missedvulnerabilities.md` + PoCs + `audit_retro.md` as learning notes.

## Methodology

[methodology.md](methodology.md) describes the full pipeline: contest recon → adversarial review →
evidence capture → measured-severity calibration → answer-key post-mortem (training audits only).

## Private engagements (honorable mentions)

Metrics, Tare, and FireLight audit contests were performed under confidentiality agreements.
No code or findings from those engagements are included in this repository.

## License

Our authored artifacts (reports, PoCs, notes, this documentation) are licensed under
[CC-BY-4.0](LICENSE.md). Audited source code and vendored libraries retain their original
licenses (see each `evidence/` directory).