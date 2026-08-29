# Removing an allowed token (`setAllowedToken(token, false)`) permanently locks LP principal — re-allow forks to an empty vault

## Description

`setAllowedToken` only toggles a mapping entry. The `AssetToken` contract that holds the vaulted underlying is
created once and **never destroyed, migrated, or emptied** when a token is delisted. Every access path
(`deposit`/`redeem`/`flashloan`) resolves the asset *through the live mapping*, so once the entry is deleted the
entire vault becomes unreachable — and re-adding the token creates a brand-new empty `AssetToken`, permanently
orphaning the old vault's funds. There is no withdrawal function that can reach the orphaned address.

```solidity
// src/protocol/ThunderLoan.sol:228-245 — @> deleting the mapping entry does NOT empty the AssetToken vault
function setAllowedToken(IERC20 token, bool allowed) external onlyOwner returns (AssetToken) {
    if (allowed) {
        if (address(s_tokenToAssetToken[token]) != address(0)) {
            revert ThunderLoan__AlreadyAllowed();
        }
        ...
        AssetToken assetToken = new AssetToken(address(this), token, name, symbol); // @> fresh EMPTY vault
        s_tokenToAssetToken[token] = assetToken;
        ...
    } else {
        AssetToken assetToken = s_tokenToAssetToken[token];
        delete s_tokenToAssetToken[token];   // @> vault (and its balance) orphaned in place
        ...
    }
}
```

```solidity
// src/protocol/ThunderLoan.sol:161-178 — @> redeem resolves the vault ONLY through the current mapping
function redeem(IERC20 token, uint256 amountOfAssetToken) external revertIfZero(amountOfAssetToken) revertIfNotAllowedToken(token) {
    AssetToken assetToken = s_tokenToAssetToken[token];   // @> old vault unreachable after delete
    ...
    assetToken.transferUnderlyingTo(msg.sender, amountUnderlying);
}
```

The `AssetToken` implementation has no public function and no `onlyThunderLoan` path that can withdraw from the
orphaned vault, and `ThunderLoan` has no migration/liquidation flow for delisted tokens (both `ThunderLoan.sol` and
`ThunderLoanUpgraded.sol` share this design).

## Root Cause

`setAllowedToken` separates "registration" from "custody". The vaulted principal lives in a per-token contract,
but every access path depends on a mapping entry that `setAllowedToken(false)` deletes. Delisting a token — a
routine admin action — strands the underlying with no withdrawal, migration, or emergency-exit path.

## Risk

**Likelihood**: Requires the owner to call `setAllowedToken(token, false)` (documented admin action, e.g.
delisting a token after an incident). Relies on a trusted-actor trigger; downrate if the contest's trust model
treats all admin actions as benign.

**Impact**: Permanent, unrecoverable loss of access to all LP principal in that token's vault (stuck, not
recoverable by anyone, including the owner). Re-adding the token boots an empty vault, so the market "works
again" while the old balances are frozen forever. In v1/v2 release states both are affected.

## Proof of Concept

`test/poc/PocSetAllowedTokenFundLock.t.sol` (PASS):

```solidity
function test_PoC_Disallow_LocksLPFundsPermanently() public {
    tokenA.mint(lp, 10_000e18);
    vm.startPrank(lp);
    tokenA.approve(address(tl), type(uint256).max);
    tl.deposit(tokenA, 10_000e18);           // LP vaults 10k tokenA
    vm.stopPrank();
    address oldVault = address(asset);
    assertEq(tokenA.balanceOf(oldVault), 10_000e18);

    vm.prank(address(this));
    tl.setAllowedToken(tokenA, false);       // @> normal delist

    vm.expectRevert();                        // @> redeem now impossible: NotAllowedToken
    vm.prank(lp);
    tl.redeem(tokenA, type(uint256).max);

    vm.prank(address(this));
    AssetToken newAsset = tl.setAllowedToken(tokenA, true); // re-allow: forks an EMPTY vault
    assertTrue(address(newAsset) != oldVault);
    assertEq(newAsset.totalSupply(), 0);

    assertEq(tokenA.balanceOf(oldVault), 10_000e18);  // @> old vault still holds the 10k
    assertEq(asset.balanceOf(lp), 10_000e18);          // @> LP's shares are phantom in an unreachable pool
    assertEq(newAsset.balanceOf(lp), 0);               // @> no path to the old funds
}
```

Run: `forge test --match-contract PocSetAllowedTokenFundLock -vv`.

## Recommended Mitigation

- Do not orphan vaults: on `setAllowedToken(false)`, either keep the mapping so LPs can still `redeem` (only
  block new deposits/flash loans), or add an explicit owner/any-user `withdrawDelisted(token, asset)` that
  allows each LP to burn their shares and pull the underlying.
- Re-allowing a previously-delisted token should reuse (and re-enable) the existing `AssetToken` rather than
  deploying a new one.