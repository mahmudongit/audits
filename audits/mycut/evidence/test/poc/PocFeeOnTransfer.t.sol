// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {FeeOnTransferERC20} from "./FeeOnTransferERC20.sol";

/// @title PoC: Fee-on-Transfer Token Underfunds Pot
/// @notice fundContest() transfers totalRewards via transferFrom, but fee-on-transfer tokens
///         deliver less to the Pot. remainingRewards tracks the full amount, so the last
///         claimant(s) revert due to insufficient Pot balance, permanently locking their rewards.
contract PocFeeOnTransfer is Test {
    ContestManager public cm;
    FeeOnTransferERC20 public token;
    address public owner = makeAddr("owner");

    event Result(string message, uint256 value);

    function setUp() public {
        vm.startPrank(owner);
        cm = new ContestManager();
        token = new FeeOnTransferERC20("FEE", "FEE", 10);
        token.approve(address(cm), type(uint256).max);
        vm.stopPrank();
    }

    function test_PoC_FeeOnTransferUnderfunds() public {
        address[] memory players = new address[](3);
        players[0] = makeAddr("alice");
        players[1] = makeAddr("bob");
        players[2] = makeAddr("charlie");
        uint256[] memory rewards = new uint256[](3);
        rewards[0] = 3 ether;
        rewards[1] = 3 ether;
        rewards[2] = 3 ether;

        vm.startPrank(owner);
        token.mint(owner, 10 ether);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), 9 ether);
        cm.fundContest(0);
        vm.stopPrank();

        emit Result("Pot balance:", token.balanceOf(potAddr));
        emit Result("remainingRewards:", Pot(potAddr).getRemainingRewards());

        vm.prank(makeAddr("alice"));
        Pot(potAddr).claimCut();

        vm.prank(makeAddr("bob"));
        Pot(potAddr).claimCut();

        vm.prank(makeAddr("charlie"));
        try Pot(potAddr).claimCut() {
            revert("Charlie should not succeed");
        } catch {
            emit Result("Charlie claim reverted - Pot underfunded!", 0);
        }

        emit Result("Charlie balance:", token.balanceOf(makeAddr("charlie")));
        assertEq(token.balanceOf(makeAddr("charlie")), 0, "Charlie lost his reward");
        assertEq(Pot(potAddr).getRemainingRewards(), 3 ether, "3 ether remaining but Pot has less");
    }
}
