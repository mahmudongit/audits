# Upgrade storage-slot collision: after v1 -> v2 upgrade `s_flashLoanFee` reads stale `1e18` -> 100% flash-loan fee

## Description

The protocol has an in-scope, planned upgrade `ThunderLoan -> ThunderLoanUpgraded`. The two implementations
store their state differently — a variable was deleted — so nothing occupies `slot4` in v2 where v1 had a
different variable.

```solidity
// src/protocol/ThunderLoan.sol:95-99 — @> v1 layout
uint256 private s_feePrecision;  // slot4 — initialized to 1e18 in initialize()
uint256 private s_flashLoanFee;  // slot5 — initialized to 3e15 (0.3%) in initialize()
```

```solidity
// src/upgradedProtocol/ThunderLoanUpgraded.sol:98 — @> v2 DELETED s_feePrecision from storage
// (now a constant FEE_PRECISION), so s_flashLoanFee SHIFTS into slot4
uint256 private s_flashLoanFee; // @> slot4 — reuses v1's s_feePrecision storage
```

```solidity
// src/upgradedProtocol/ThunderLoanUpgraded.sol:246-251 — @> reads 1e18 as the fee -> 100% of borrow
function getCalculatedFee(IERC20 token, uint256 amount) public view returns (uint256 fee) {
    uint256 valueOfBorrowedToken = (amount * getPriceInWeth(address(token))) / FEE_PRECISION;
    fee = (valueOfBorrowedToken * s_flashLoanFee) / FEE_PRECISION;
}
```

UUPS performs no storage migration on `upgradeToAndCall`. After the upgrade, `s_flashLoanFee` is read from
`slot4`, which still holds the v1 `s_feePrecision` value `1e18`. `initialize()` cannot be re-run (the
`Initializable` guard), so the only way to restore a sane fee is a manual `updateFlashLoanFee()` call that the
protocol has no scheduled step to perform.

## Root Cause

An upgradeable contract changed storage layout by removing a state variable and converting an identical value to
a `constant`, shifting every downstream variable one slot. No migration/backfill was provided, so the fee field
inherits the stale precision value.

## Risk

**Likelihood**: Certain. The upgrade is part of the in-scope protocol plan; performing it deterministically
produces the broken state (the PoC shows it for the exact scoped upgrade pair). No privileged error beyond
performing the intended upgrade — the v2 code itself is the defect.

**Impact**:

- `getFee() == 1e18` -> `getCalculatedFee` returns **100% of the borrowed value** as the fee. Every flash loan
  costs its full principal in fees, making the lending functionality unusable for borrowers and collapsing the
  LP market until an unplanned manual fix.
- Because the fee also feeds `updateExchangeRate` (see the exchange-rate finding), the collateral damage is
  amplified: a giant fee is credited to LP claims while backing grows only by the fee actually repaid.

## Proof of Concept

`test/poc/PocUpgradeSlotCollision.t.sol` (asserts the buggy post-upgrade state):

```solidity
function test_PoC_UpgradeCollision_100PercentFee() public {
    // deploy v1 over a proxy + initialize (matches production deployment)
    ThunderLoan v1 = new ThunderLoan();
    ERC1967Proxy proxy = new ERC1967Proxy(address(v1), "");
    ThunderLoanUpgraded thunderLoan = ThunderLoanUpgraded(address(proxy));
    thunderLoan.initialize(address(factory));

    // perform the in-scope upgrade v1 -> v2
    vm.startPrank(thunderLoan.owner());
    ThunderLoanUpgraded v2 = new ThunderLoanUpgraded();
    ThunderLoanUpgraded(address(proxy)).upgradeToAndCall(address(v2), "");
    vm.stopPrank();

    // fee now reads the stale s_feePrecision value 1e18 instead of 0.3%
    uint256 fee = ThunderLoanUpgraded(address(proxy)).getFee();
    assertEq(fee, 1e18, "post-upgrade fee is 100% (should be 3e15 = 0.3%)");

    // and getCalculatedFee returns the FULL borrowed value
    uint256 calculated = ThunderLoanUpgraded(address(proxy)).getCalculatedFee(tokenA, 1000e18);
    uint256 valueOfBorrow = (1000e18 * price) / FEE_PRECISION;
    assertEq(calculated, valueOfBorrow, "fee == 100% of the borrow value");
}
```

Run: `forge test --match-contract PocUpgradeSlotCollision -vv` (PASS).

## Recommended Mitigation

- Keep the storage slot occupied (don't delete `s_feePrecision`): keep `uint256 private s_feePrecision;` in v2
  (unused or repurposed) so `s_flashLoanFee` stays at `slot5` across the upgrade.
- Alternatively, backfill `s_flashLoanFee` in the upgrade call (`upgradeToAndCall(v2, callData)` to a
  `postUpgradeSetup()` that sets the fee), and add it to the upgrade checklist.