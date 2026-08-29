// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: H-01 - Manager 10% cut is permanently stuck in ContestManager
/// @notice Pot is Ownable(msg.sender); ContestManager deploys it, so Pot's owner is the
///         ContestManager (not the end user). closePot() transfers the 10% managerCut to
///         msg.sender == ContestManager, which has NO withdraw function -> the cut is
///         permanently stranded in the ContestManager contract.
contract PocOwnerCutStuck is Test {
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

    /// @notice No player claims. After close, 10% of remaining goes to ContestManager and is stuck.
    function test_PoC_ManagerCutStuck() public {
        address[] memory players = new address[](2);
        players[0] = makeAddr("p0");
        players[1] = makeAddr("p1");
        uint256[] memory rewards = new uint256[](2);
        rewards[0] = 10 ether;
        rewards[1] = 10 ether;

        vm.startPrank(owner);
        token.mint(owner, 20 ether);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), 20 ether);
        cm.fundContest(0);
        vm.stopPrank();

        // No one claims -> remainingRewards = 20 ether at close
        vm.warp(block.timestamp + 91 days);
        vm.startPrank(owner);
        cm.closeContest(potAddr);
        vm.stopPrank();

        uint256 managerBalance = token.balanceOf(address(cm));
        emit Result("ContestManager token balance:", managerBalance);

        // 10% of 20 ether = 2 ether landed in ContestManager
        assertEq(managerBalance, 2 ether, "Manager cut should be in ContestManager");
        // No function anywhere can withdraw from ContestManager -> funds are stuck.
        // Confirm the ContestManager holds value with no outflow path.
        assertGt(token.balanceOf(address(cm)), 0, "ContestManager holds stranded cut");
    }
}
