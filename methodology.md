# Audit Methodology

The same pipeline produces every report and PoC in this repository. It is a working
process documented honestly — including the parts that failed — rather than a sales pitch.

## 1. Contest recon (before any code review)

Read, in order: the scope/RULES, the `README`, the trust model / assumptions / accepted risks
(TMAAR), judge notes, and the audit-notes left by the protocol.

Outputs / rules:
- A scope map: every in-scope file, function, and who is a *trusted* actor (those calls are not
  findings).
- The supported-assets matrix: token semantics listed in the README (decimals, fee-on-transfer,
  rebasing, approval quirks) that any accounting code must respect. Recon outputs, for example,
  "USDT / 6dp / 1e30-priced pools" before any formula is reviewed.
- Known weak spots flagged at this stage (reentrancy surfaces, front-running exposure, no
  access control) — but **no severities assigned before analysis**.

Why this stage exists: most "missed" findings trace back to assumptions made *before* review —
e.g. "tokens are standard 18dp" when the README advertises fee-on-transfer tokens. See the
Thunder Loan post-mortem.

## 2. Evidence-first capture (training audits only)

Before reading any answer key, commit in the working repo:
- an inventory of state variables and their invariants;
- an exploit-profile / hypothesis list;
- question plantings for the grading scheme.

This freezes the audit's actual thought process so the post-mortem compares apples to apples.

## 3. Adversarial review

Each contract is attacked from the outside in:
- **attacker-auditor** — adversarial prompts and systematic attack paths (who can reach this
  function, at what permission, with what profit).
- **defi-logic-auditor** — cross-contract invariants: claims vs backing, fee math vs token
  decimals, balance checks at every state boundary.
- **exploit-intelligence** — attack templates from real-world exploits so we recognize *shapes*,
  not just textbook classes (e.g. deposit-repay vault drain, phantom-share fee crediting).
- **static-fuzz-engine / invariant-fuzzing-suite** — Slither detectors and Foundry
  invariant/property fuzzing to push on the invariants mechanically.

Every candidate goes through **finding-validator** before a PoC:
- rule out admin-error and trusted-actor paths;
- rule out no-economic-impact, unreachable, and out-of-scope cases;
- profit test before discard: if reasoning says "not possible", *run it before believing it*.

## 4. Evidence, not opinion

- Each finding gets a **runnable PoC** against the unpatched code, committed with the report.
- Fix-by-simulation: PoCs show the invariant that must be restored (e.g. `sum(claims) <=
  backing`), so a fix review is a check of that invariant, not a code diff.
- Rejected findings are kept in a validator log with the *reason* they were rejected — this is
  what trains judgment.

## 5. Severity = measured economic band, never the pattern name

Severity is assigned from the measured dollar band of the abuse, not from the name of the
vulnerability class:

```
DoS severity = (reverting band in USD) × (realistic traffic in that band)
```

A "DoS" that only bites on sub-cent loans is Low, not High — even if the mechanism is real.
A fee formula that pays *more than the principal* on a listed asset is Critical regardless of
how "edge-case" the asset sounds. If the arithmetic produces an economically negligible band,
the finding is filed as Low/QA and the mechanism is noted — not inflated.

## 6. Verification pass

Before anything leaves the repo: re-run the PoC suites, re-check every claim in every report
against the executing code, and re-derive any closed-form math from the code. No claim is
written into a report that does not have a passing test behind it. If a PoC test suite is
found to be broken (e.g. a consumed `vm.prank` or an unfunded value sender), the harness is
fixed mechanically and the fix is **documented** — assertions are never altered to force a pass.

## 7. Post-mortem against the answer key (training audits only)

- Advance-only: the answer key is read only after the audit is frozen; findings are marked
  found/missed/incorrect.
- Every missed finding is re-derived from first principles until a passing PoC exists, and the
  *reason it was missed* is isolated (assumption, tool gap, reasoning path, or severity framing).
- Audit-notes, the validator log, and the retro doc (misses, false positives, wasted paths) are
  committed as learning artifacts — see `thunderloan/missedvulnerabilities.md` and
  `thunderloan/audit_retro.md` for a complete worked example.

## What this produces

For each audit: a scope/trust map, a findings index, runnable PoCs, a rejected-findings log,
and (for training) a retro. No claims stand without a passing test.