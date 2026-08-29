// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: M-01 - Zero claimants -> ~all remaining funds stranded in Pot
/// @notice If NO player claims before close, closePot() computes:
///         managerCut    = remainingRewards / 10
///         claimantCut   = (remainingRewards - managerCut) / i_players.length
///         and loops over claimants[] (empty) -> the loop body never runs.
///         Result: 90% of the reward pool is permanently stuck in the Pot
///         (same wrong-count root cause as HIGH-2, here the cleanest 0-claimant manifestation).
contract PocZeroClaimants is Test {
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

    function test_PoC_ZeroClaimantsLocksFunds() public {
        uint256 totalPlayers = 5;
        address[] memory players = new address[](totalPlayers);
        for (uint256 i = 0; i < totalPlayers; i++) {
            players[i] = makeAddr(string(abi.encodePacked("player", vm.toString(i))));
        }
        uint256[] memory rewards = new uint256[](totalPlayers);
        for (uint256 i = 0; i < totalPlayers; i++) {
            rewards[i] = 10 ether;
        }

        vm.startPrank(owner);
        token.mint(owner, 50 ether);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), 50 ether);
        cm.fundContest(0);
        vm.stopPrank();

        // No one claims
        vm.warp(block.timestamp + 91 days);
        vm.prank(owner);
        cm.closeContest(potAddr);

        uint256 potBalance = token.balanceOf(potAddr);
        emit Result("Pot balance after close (0 claimants):", potBalance);

        // managerCut = 5 ether to ContestManager (stuck there too); ~45 ether stuck in Pot
        assertEq(potBalance, 45 ether, "45 ether stranded in Pot with zero claimants");
    }
}
