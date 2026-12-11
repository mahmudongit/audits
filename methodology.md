# Audit Methodology

## Process

1. **Scope:** map in-scope contracts, external dependencies, privileged roles, assets, and trust assumptions.
2. **Manual review:** trace user and privileged call paths, state transitions, accounting, and protocol invariants.
3. **Invariant design:** turn claims, balances, ownership, and access rules into explicit properties before testing.
4. **Fuzzing:** run Foundry property/stateful fuzz tests and Echidna campaigns against those invariants.
5. **Tool-assisted triage:** use Slither to surface patterns, then manually validate or reject every candidate.
6. **PoC validation:** reproduce only confirmed findings on the original code with runnable Foundry tests.
7. **Fix re-check:** rerun the relevant PoCs and invariant suite after fixes, and review mitigation completeness.

## Tools

**Foundry** for PoCs and invariant/property fuzzing, **Slither** for static analysis, and **Echidna** for property-based fuzzing.

## Client deliverables

- **Report:** PDF and Markdown, with scope, findings, technical impact, runnable PoC references, and mitigation guidance.
- **Severity:** Critical, High, Medium, Low, or Informational, based on likely impact and exploitability.
- **Re-check:** one fix re-check is included for the delivered findings.

## Embedded example: Thunder Loan exchange-rate accounting

`updateExchangeRate()` adds a calculated fee as if it were backing, but the fee is not collected in every deposit path. Once the exchange rate is above `1e18`, each added fee creates more LP claims than underlying tokens, eventually making the vault insolvent.

```solidity
uint256 newExchangeRate =
    s_exchangeRate * (totalSupply() + fee) / totalSupply();
```

The Foundry PoC deposits at a `1 tokenA = 1000 WETH` pool price and produces a `4x` exchange-rate jump with only `10,000` backing against `40,000` LP claims. A separate PoC applies the same flawed rate step repeatedly and observes claims far beyond backing.

### Reproduce with Foundry

The full test is at [`PocHonestDepositInsolvency.t.sol`](audits/thunderloan/evidence/test/poc/PocHonestDepositInsolvency.t.sol).

```solidity
function test_PoC_HonestFirstDeposit_4xRate_Insolvent() public {
    tokenA.mint(lp, 10_000e18);
    vm.startPrank(lp);
    tokenA.approve(address(tl), type(uint256).max);
    tl.deposit(tokenA, 10_000e18);
    vm.stopPrank();

    assertEq(asset.getExchangeRate(), 4e18);
    assertEq(tokenA.balanceOf(address(asset)), 10_000e18);
    assertEq((asset.balanceOf(lp) * asset.getExchangeRate()) / 1e18, 40_000e18);
}
```

Run it with:

```bash
cd audits/thunderloan/evidence
forge test --match-contract PocHonestDepositInsolvency -vv
```
