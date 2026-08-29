// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: H-03 - Duplicate player overwrites mapping entry (value vanishes)
/// @notice The Pot constructor uses `playersToRewards[player] = i_rewards[i]` with '=',
///         not '+='. If the players array contains the SAME address twice (or a new contest
///         is built from a ledger with duplicate entries), the later entry OVERWRITES the
///         earlier one. The earlier reward is silently dropped: sum(assigned) < sum(funded),
///         and the difference stays locked in the Pot (compounded by the divisor bug).
contract PocDuplicatePlayers is Test {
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

    /// @notice 'alice' appears twice in players with 10 ether each. The second entry overwrites,
    ///         so alice can only claim the last 10 ether; the other 10 ether is unmapped.
    function test_PoC_DuplicatePlayerOverwrites() public {
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");

        address[] memory players = new address[](3);
        players[0] = alice;
        players[1] = bob;
        players[2] = alice; // duplicate key
        uint256[] memory rewards = new uint256[](3);
        rewards[0] = 10 ether;
        rewards[1] = 10 ether;
        rewards[2] = 10 ether;

        vm.startPrank(owner);
        token.mint(owner, 30 ether);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), 30 ether);
        cm.fundContest(0);
        vm.stopPrank();

        emit Result("alice assigned:", Pot(potAddr).checkCut(alice));
        emit Result("bob assigned:", Pot(potAddr).checkCut(bob));

        // alice can claim only the last 10 ether (overwrote the first 10)
        assertEq(Pot(potAddr).checkCut(alice), 10 ether, "duplicate overwrite dropped a reward");

        // Sum of assignable rewards < total funded (10 ether vanished from the mapping)
        uint256 sumAssigned = Pot(potAddr).checkCut(alice) + Pot(potAddr).checkCut(bob);
        emit Result("sum assigned:", sumAssigned);
        assertLt(sumAssigned, 30 ether, "assigned must be less than funded");
    }
}
