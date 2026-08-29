# Permanent Fund Loss in `closePot()` Due to Incorrect Divisor

## Description

When `closePot()` is called after the 90-day lockup, it redistributes unclaimed rewards to the players who claimed (the `claimants` array). The per-claimant share is calculated by dividing the available pool by `i_players.length` (the total number of players in the contest).

However, the loop only iterates over `claimants` (players who actually called `claimCut()`). When not all players claim, the divisor is larger than the number of recipients, causing each claimant to receive a smaller share than they should. The undistributed difference is permanently locked in the Pot contract.

```solidity
// src/Pot.sol:57-60
uint256 managerCut = remainingRewards / managerCutPercent;
i_token.transfer(msg.sender, managerCut);

@> uint256 claimantCut = (remainingRewards - managerCut) / i_players.length;  // @> divides by TOTAL players
for (uint256 i = 0; i < claimants.length; i++) {  // @> but only distributes to CLAIMANTS
    _transferReward(claimants[i], claimantCut);
}
```

## Risk

**Likelihood**:

* Any contest where some players fail to call `claimCut()` before the 90-day window closes — extremely likely in public competitions with large player pools, abandoned accounts, or lost keys

**Impact**:

* The difference between `i_players.length` and `claimants.length` creates a permanent fund leak. With 5 players and 2 claimants: `claimantCut = pool / 5` but only `2 × claimantCut` is distributed, permanently locking **60%** of the unclaimed reward pool

* In the PoC: 50 ether funded, 20 claimed, 30 remaining → 16.2 ether (54%) permanently locked with no recovery mechanism

## Proof of Concept

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: Fund Loss — claimantCut divides by i_players.length, not claimants.length
contract PocPrecisionLoss is Test {
    ContestManager public cm;
    ERC20Mock public token;
    address public owner = makeAddr("owner");

    event Result(string message, uint256 value);

    function setUp() public {
        vm.startPrank(owner);
        cm = new ContestManager();
        token = new ERC20Mock("WETH", "WETH", owner, 100_000_000 ether);
        token.approve(address(cm), type(uint256).max);
        vm.stopPrank();
    }

    function test_PoC_UnclaimedFundsLocked() public {
        // 5 players with 10 ether each, only 2 claim
        address[] memory players = new address[](5);
        for (uint256 i = 0; i < 5; i++) {
            players[i] = makeAddr(string(abi.encodePacked("player", vm.toString(i))));
        }
        uint256[] memory rewards = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            rewards[i] = 10 ether;
        }

        vm.startPrank(owner);
        token.mint(owner, 50 ether);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), 50 ether);
        cm.fundContest(0);
        vm.stopPrank();

        // Only 2 of 5 players claim
        vm.prank(players[0]);
        Pot(potAddr).claimCut();
        vm.prank(players[1]);
        Pot(potAddr).claimCut();

        emit Result("remainingRewards:", Pot(potAddr).getRemainingRewards()); // 30 ether
        emit Result("Pot balance:", token.balanceOf(potAddr));                // 30 ether

        vm.warp(block.timestamp + 91 days);
        vm.prank(owner);
        cm.closeContest(potAddr);

        uint256 potBalanceAfter = token.balanceOf(potAddr);
        emit Result("Pot balance after close:", potBalanceAfter);  // 16.2 ether locked

        assertGt(potBalanceAfter, 0, "Funds permanently locked in Pot");
    }
}
```

## Recommended Mitigation

```diff
- uint256 claimantCut = (remainingRewards - managerCut) / i_players.length;
+ uint256 claimantCut = (remainingRewards - managerCut) / claimants.length;
  for (uint256 i = 0; i < claimants.length; i++) {
      _transferReward(claimants[i], claimantCut);
  }
```
