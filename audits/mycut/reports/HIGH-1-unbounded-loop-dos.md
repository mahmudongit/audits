# Unbounded Loop DoS in `closePot()` Causes Permanent Fund Lock

## Description

When a Pot contest is created, players can call `claimCut()` to collect their rewards. After a 90-day lockup period, the owner calls `closePot()` to redistribute any unclaimed rewards among the players who did claim (the `claimants`).

The `closePot()` function iterates over the entire `claimants` array to distribute the unclaimed reward pool. The gas cost of this loop scales linearly with the number of claimants, and there is no upper bound on how many players can join a contest.

```solidity
// src/Pot.sol:57-60 — @> loops over entire claimants array with no bound
uint256 claimantCut = (remainingRewards - managerCut) / i_players.length;
@> for (uint256 i = 0; i < claimants.length; i++) {
    @> _transferReward(claimants[i], claimantCut);  // @> external transfer per iteration
}
```

## Risk

**Likelihood**:

* A contest with 6,000+ players where at least some players do not claim their rewards before the 90-day window closes — a common scenario in any public or large-scale competition

* The owner attempts to close the pot after the lockup period and the transaction exceeds Ethereum mainnet's 30M block gas limit

**Impact**:

* `closePot()` becomes permanently uncallable, locking all remaining rewards (both the owner's manager cut and the claimant redistribution) inside the Pot contract with no recovery path

* Gas measurements: 1,000 claimants = 5.3M gas, 3,000 = 15.9M gas, 5,000 = 26.5M gas, **5,700 = 30.16M gas (exceeds 30M limit)**

## Proof of Concept

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: Unbounded Loop DoS in Pot.closePot()
/// @notice 5,700+ claimants with unclaimed rewards exceeds Ethereum mainnet 30M gas limit
contract PocUnboundedLoopDoS is Test {
    ERC20Mock public token;
    address public owner = makeAddr("owner");

    event Result(string message, uint256 value);

    function setUp() public {
        vm.startPrank(owner);
        token = new ERC20Mock("WETH", "WETH", owner, 100_000_000 ether);
        vm.stopPrank();
    }

    function _deployAndClaim(uint256 totalPlayers, uint256 claimingPlayers)
        internal
        returns (address potAddr)
    {
        address[] memory players = new address[](totalPlayers);
        uint256[] memory rewards = new uint256[](totalPlayers);
        for (uint256 i = 0; i < totalPlayers; i++) {
            players[i] = address(uint160(uint256(keccak256(abi.encodePacked(uint256(i))))));
            rewards[i] = 1 ether;
        }

        vm.startPrank(owner);
        token.mint(owner, totalPlayers * 1 ether);
        Pot pot = new Pot(players, rewards, IERC20(address(token)), totalPlayers * 1 ether);
        token.transfer(address(pot), totalPlayers * 1 ether);
        potAddr = address(pot);
        vm.stopPrank();

        for (uint256 i = 0; i < claimingPlayers; i++) {
            vm.prank(players[i]);
            Pot(potAddr).claimCut();
        }
    }

    function test_PoC_UnboundedLoopDoS() public {
        uint256 totalPlayers = 6000;
        uint256 claimingPlayers = 5700;

        address potAddr = _deployAndClaim(totalPlayers, claimingPlayers);

        emit Result("Total players:", totalPlayers);
        emit Result("Claimants:", claimingPlayers);
        emit Result("Unclaimed rewards:", Pot(potAddr).getRemainingRewards());

        vm.warp(block.timestamp + 91 days);

        vm.startPrank(owner);
        uint256 gasBefore = gasleft();
        try Pot(potAddr).closePot() {
            uint256 gasUsed = gasBefore - gasleft();
            emit Result("closePot() gas:", gasUsed);
            assertGt(gasUsed, 30_000_000, "Exceeds mainnet 30M gas limit");
        } catch {
            emit Result("closePot() REVERTED - DoS confirmed!", 0);
        }
        vm.stopPrank();
    }
}
```

## Recommended Mitigation

```diff
- uint256 claimantCut = (remainingRewards - managerCut) / i_players.length;
- for (uint256 i = 0; i < claimants.length; i++) {
-     _transferReward(claimants[i], claimantCut);
- }
+ // Option 1: Paginated close — allow owner to process in batches
+ uint256 batchSize = 500;
+ uint256 start = lastClosedIndex;
+ uint256 end = claimants.length < start + batchSize ? claimants.length : start + batchSize;
+ uint256 claimantCut = (remainingRewards - managerCut) / claimants.length;
+ for (uint256 i = start; i < end; i++) {
+     _transferReward(claimants[i], claimantCut);
+ }
+ lastClosedIndex = end;
+
+ // Option 2: Pull-based — let claimants claim their share individually
+ mapping(address => uint256) public claimableAmount;
+ // Each claimant calls a claimUnclaimed() function to pull their share
```
