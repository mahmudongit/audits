# Snowman Airdrop — audit evidence

| | |
|---|---|
| Protocol | Snowman Merkle Airdrop (Snow ERC20 + Snowman NFT + EIP-712 merkle claim) |
| Scope | `Snow`, `Snowman`, `SnowmanAirdrop` (+ `MockWETH`) |
| Solidity | 0.8.24, OpenZeppelin 5.0.2, forge-std 1.9.2 |
| Findings | 1 Critical · 2 High · 3 Medium · 1 Low |
| Evidence | 7/7 PoCs pass against unpatched sources |

## Findings

| Severity | Finding | Report |
|---|---|---|
| Critical | `Snowman.mintSnowman` has no access control — anyone mints unlimited NFTs | [01-critical-open-mint.md](submissions/01-critical-open-mint.md) |
| High | `claimSnowman` never enforces a one-time claim (`s_hasClaimedSnowman` written, never checked) | [02-high-no-once-guard.md](submissions/02-high-no-once-guard.md) |
| High | EIP-712 signature replayable — no nonce or deadline | [03-high-replayable-signature.md](submissions/03-high-replayable-signature.md) |
| Medium | `buySnow` double-charges and silently keeps overpaid ETH | [04-medium-buysnow-double-charge.md](submissions/04-medium-buysnow-double-charge.md) |
| Medium | `s_earnTimer` is global, not per-user → earn is griefable for the whole protocol | [05-medium-global-earn-cooldown.md](submissions/05-medium-global-earn-cooldown.md) |
| Medium | "Burned" Snow is permanently locked in the airdrop (`collectFee` only sweeps WETH/ETH) | [06-medium-locked-snow.md](submissions/06-medium-locked-snow.md) |
| Low | `MESSAGE_TYPEHASH` typo (`"addres"`) breaks off-chain signers that use the standard typehash | [07-low-typehash-typo.md](submissions/07-low-typehash-typo.md) |

`submissions/` and the merkle fixture (`script/flakes/`) are copied unmodified. The PoC suite
lives in `evidence/test/PoCSnowman.t.sol`.

## Honest note on the PoC harness

The PoC suite shipped with the contest was structurally broken and could not pass as-is
(2/7 without fixes). Two mechanical harness bugs, none affecting assertions:

1. `vm.prank(who)` was consumed by the `snow.s_buyFee()` staticcall evaluated in the `{value:...}`
   argument, so `buySnow` minted to the test contract instead of `who` → the "claim" tests failed at
   `SA__ZeroAmount`. Fixed with `vm.startPrank`/`vm.stopPrank`.
2. Value-bearing pranked buys debited the *caller* account, which was never funded in the
   double-charge test → `EvmError: OutOfFunds`. Fixed by funding the value sender.

Every fix is a one-line harness change, annotated `harness fix:` in the test file; the exploit
logic and assertions are byte-for-byte the published PoC's. The fix list is visible via the
commit diff on `evidence/test/PoCSnowman.t.sol`.

## Run the evidence

```bash
cd evidence
forge build
forge test    # 7 tests, all PASS
```

`foundry.toml` requires `ffi = true` and `fs_permissions read-write ./` (the PoC reads the
merkle fixture at `script/flakes/output.json`) — both as in the contest config.

## Reproducibility

`evidence/` bundles `src/` (unpatched), the PoC, `script/flakes/` (merkle fixture),
`foundry.toml`, `LICENSE`, and vendored `lib/` (OpenZeppelin 5.0.2 + forge-std 1.9.2,
cloned from their public tags) — no network needed.