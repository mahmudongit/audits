// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: Fund Loss in closePot() - claimantCut divides by i_players.length
/// @notice closePot() calculates claimantCut as (remainingRewards - managerCut) / i_players.length,
///         but only distributes it to claimants[]. If not all players claimed, funds are
///         permanently locked in the Pot.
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

    /// @notice 5 players, only 2 claim. closePot() divides by 5 but only pays 2.
    ///         60% of the unclaimed reward pool is permanently locked.
    function test_PoC_UnclaimedFundsLocked() public {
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

        vm.prank(players[0]);
        Pot(potAddr).claimCut();
        vm.prank(players[1]);
        Pot(potAddr).claimCut();

        emit Result("remainingRewards:", Pot(potAddr).getRemainingRewards());
        emit Result("Pot balance:", token.balanceOf(potAddr));

        vm.warp(block.timestamp + 91 days);
        vm.prank(owner);
        cm.closeContest(potAddr);

        uint256 potBalanceAfter = token.balanceOf(potAddr);
        emit Result("Pot balance after close:", potBalanceAfter);

        assertGt(potBalanceAfter, 0, "Funds permanently locked in Pot");
    }
}
