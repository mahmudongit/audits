// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {FalseReturnERC20} from "./FalseReturnERC20.sol";

/// @title PoC: Unchecked Token Transfer Return Value
/// @notice Pot.sol uses IERC20.transfer() without checking the return value.
///         With non-compliant tokens that return false on failure instead of reverting,
///         transfers fail silently while state is already updated, permanently locking funds.
contract PocUncheckedTransfer is Test {
    FalseReturnERC20 public token;
    address public owner = makeAddr("owner");

    event Result(string message, uint256 value);

    function setUp() public {
        vm.startPrank(owner);
        token = new FalseReturnERC20("BAD", "BAD");
        vm.stopPrank();
    }

    /// @notice Pot has 1 ether but owes 2 ether. Second claim silently fails.
    ///         State marks reward as claimed, remainingRewards decremented, but no tokens sent.
    function test_PoC_ClaimCutSilentFailure() public {
        address[] memory players = new address[](2);
        players[0] = makeAddr("alice");
        players[1] = makeAddr("bob");
        uint256[] memory rewards = new uint256[](2);
        rewards[0] = 1 ether;
        rewards[1] = 1 ether;

        vm.startPrank(owner);
        token.mint(owner, 2 ether);
        Pot pot = new Pot(players, rewards, IERC20(address(token)), 2 ether);

        token.transfer(address(pot), 1 ether);
        vm.stopPrank();

        emit Result("Pot balance:", token.balanceOf(address(pot)));

        vm.prank(makeAddr("alice"));
        pot.claimCut();

        emit Result("After Alice claims - Pot balance:", token.balanceOf(address(pot)));
        emit Result("After Alice claims - remainingRewards:", pot.getRemainingRewards());

        vm.prank(makeAddr("bob"));
        pot.claimCut();

        emit Result("After Bob claims - Bob balance:", token.balanceOf(makeAddr("bob")));
        emit Result("After Bob claims - remainingRewards:", pot.getRemainingRewards());

        assertEq(token.balanceOf(makeAddr("bob")), 0, "Bob got nothing - transfer returned false");
        assertEq(pot.getRemainingRewards(), 0, "remainingRewards decremented despite failed transfer");
        assertEq(token.balanceOf(address(pot)), 0, "Pot drained even though Bob never received funds");
    }
}
