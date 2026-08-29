// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title Invariant: no value settles in the ContestManager (which has no withdraw path)
/// @notice H-01: Pot is owned by ContestManager (Ownable(msg.sender) at construction), so the
///         10% managerCut sends value to ContestManager, which can never withdraw it.
///         Invariant: after closing a contest, the ContestManager should hold no protocol value.
contract InvariantNoStuckFundsInManager is Test {
    ContestManager public cm;
    ERC20Mock public token;
    address public owner = makeAddr("owner");
    address public potAddr;

    function setUp() public {
        vm.startPrank(owner);
        cm = new ContestManager();
        token = new ERC20Mock("WETH", "WETH", owner, 100_000_000 ether);
        token.approve(address(cm), type(uint256).max);
        address[] memory players = new address[](5);
        uint256[] memory rewards = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            players[i] = makeAddr(string(abi.encodePacked("p", vm.toString(i))));
            rewards[i] = 10 ether;
        }
        token.mint(owner, 50 ether);
        potAddr = cm.createContest(players, rewards, IERC20(address(token)), 50 ether);
        cm.fundContest(0);
        vm.stopPrank();
        vm.warp(block.timestamp + 91 days);
    }

    /// @notice after close, the ContestManager must not hold stranded reward value
    function invariant_noStuckFundsInManager() public {
        vm.prank(owner);
        cm.closeContest(potAddr);
        // The 10% cut went to the ContestManager (owner of the Pot) and is unwithdrawable
        assertEq(token.balanceOf(address(cm)), 0, "value stranded in ContestManager");
    }
}
