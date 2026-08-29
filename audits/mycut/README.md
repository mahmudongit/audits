# MyCut — audit evidence

| | |
|---|---|
| Protocol | MyCut (contest-style audit) |
| Scope | `ContestManager`, `Pot` |
| Solidity | 0.8.x, OpenZeppelin 5.0.2, Forge (Foundry) |
| Findings | 2 High · 3 Medium |
| Evidence | 9/9 PoCs pass against unpatched sources; 3 invariant-property suites are red-by-design |

## Findings

| Severity | Finding | Report | PoC / property check |
|---|---|---|---|
| High | Unbounded benchmark loop → block-gas DoS | [HIGH-1-unbounded-loop-dos.md](reports/HIGH-1-unbounded-loop-dos.md) | ✅ PoC |
| High | Incorrect divisor → reward pool under-crediting → fund loss | [HIGH-2-fund-loss-incorrect-divisor.md](reports/HIGH-2-fund-loss-incorrect-divisor.md) | ✅ PoC |
| Medium | Array-length mismatch between benchmark/reward arrays | [MED-1-array-length-mismatch.md](reports/MED-1-array-length-mismatch.md) | ✅ PoC |
| Medium | Unchecked `transfer` return values | [MED-2-unchecked-transfer-return.md](reports/MED-2-unchecked-transfer-return.md) | ✅ PoC |
| Medium | Fee-on-transfer tokens break `Pot` accounting | [MED-3-fee-on-transfer.md](reports/MED-3-fee-on-transfer.md) | ✅ PoC |

Supporting artifacts (copied from the audit at `git HEAD 946231d`, unmodified):
[FINDINGS.md](FINDINGS.md) (master findings doc), [AuditorNOTES.md](AuditorNOTES.md),
[report.html](report.html) (rendered evidence), [README.md](README.md) (contest scope).

## Invariant properties — red by design

`test/invariant/` encodes the locked-funds finding *class* as Foundry invariant properties:

- `invariant_noFundsLockedAfterClose` — fails: `45000000000000000000 wei != 0` after close.
- `invariant_noStuckFundsInManager` — fails: `5000000000000000000 wei` stranded.
- `testFuzz_ConstructorDuplicatePlayerOverwrites` — fails: duplicate-key reward overwrite drops rewards.

These properties are intentionally **red**: they falsify on the unpatched code, i.e. they are the
bug check. CI therefore gates on the 9 PoCs (green) and runs the properties separately, expecting
them to fail until the listed findings are fixed. This is honest evidence, not a flaky suite.

## Run the evidence

```bash
cd evidence
forge test --match-path "test/poc/*"             # 9 tests, all PASS (green gate)
forge test --match-path "test/invariant/*"       # 3 properties, red-by-design (see above)
```

Fuzzing configs (`echidna.yaml`, `halmos.toml`, `medusa.json`) from the audit are included.
`test/ERC20Mock.sol` (the fee-on-transfer + standard token mocks) is part of the evidence tree.

## Reproducibility

`evidence/` bundles `src/`, `test/` (PoCs + invariants + mocks), `foundry.toml`,
`remappings.txt`, and vendored `lib/` (forge-std, OZ 5.0.2) — no network needed.