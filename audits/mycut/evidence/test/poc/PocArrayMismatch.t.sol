// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: Array Length Mismatch in createContest()
/// @notice No validation that players.length == rewards.length.
///         1) rewards.length < players.length → constructor reverts (panic: array OOB)
///         2) rewards.length > players.length → excess reward entries silently ignored,
///            and totalRewards can exceed actual player rewards, causing fund misallocation
contract PocArrayMismatch is Test {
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

    /// @notice Scenario 1: fewer rewards than players → Pot constructor panics with array OOB
    function test_PoC_FewerRewardsReverts() public {
        address[] memory players = new address[](4);
        uint256[] memory rewards = new uint256[](2);
        for (uint256 i = 0; i < 4; i++) {
            players[i] = makeAddr(string(abi.encodePacked("p", vm.toString(i))));
        }
        rewards[0] = 1 ether;
        rewards[1] = 1 ether;

        vm.startPrank(owner);
        token.mint(owner, 2 ether);
        try cm.createContest(players, rewards, IERC20(address(token)), 2 ether) {
            revert("Should have reverted");
        } catch {
            emit Result("DoS: Pot creation reverts with mismatched arrays", 1);
        }
        vm.stopPrank();
    }

    /// @notice Scenario 2: more rewards than players → 3 ether silently locked
    ///         Pot receives 5 ether but only 2 ether can ever be claimed via claimCut().
    ///         The remaining 3 ether is recoverable only via closePot() redistribution.
    function test_PoC_MoreRewardsExcessLocked() public {
        address[] memory players = new address[](2);
        players[0] = makeAddr("alice");
        players[1] = makeAddr("bob");

        uint256[] memory rewards = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            rewards[i] = 1 ether;
        }

        uint256 totalRewards = 5 ether;
        vm.startPrank(owner);
        token.mint(owner, totalRewards);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), totalRewards);
        cm.fundContest(0);
        vm.stopPrank();

        vm.prank(makeAddr("alice"));
        Pot(potAddr).claimCut();
        vm.prank(makeAddr("bob"));
        Pot(potAddr).claimCut();

        assertEq(token.balanceOf(makeAddr("alice")), 1 ether, "Alice claimed 1 ether");
        assertEq(token.balanceOf(makeAddr("bob")), 1 ether, "Bob claimed 1 ether");
        assertEq(Pot(potAddr).getRemainingRewards(), 3 ether, "3 ether remains - excess from mismatched array");
    }
}
