// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ContestManager} from "../../src/ContestManager.sol";
import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title Fuzz: H-03 - Constructor mapping overwrite drops duplicate-player rewards
/// @notice The Pot constructor assigns `playersToRewards[player] = i_rewards[i]` (uses '='),
///         so duplicate players in the input array silently OVERWRITE the earlier entry.
///         INVARIANT VIOLATED: sum(assigned to players) must equal sum(funded rewards).
///         Fuzzing with random reward amounts shows the assignment never conserves when a
///         duplicate key exists. (State*less* fuzz — this is a construction-time bug, so it
///         cannot be caught by a stateful caller-invariant over claim flows.)
contract FuzzConstructorAssignedConserves is Test {
    ContestManager public cm;
    ERC20Mock public token;
    address public owner = makeAddr("owner");

    function setUp() public {
        vm.startPrank(owner);
        cm = new ContestManager();
        token = new ERC20Mock("WETH", "WETH", owner, 100_000_000 ether);
        token.approve(address(cm), type(uint256).max);
        vm.stopPrank();
    }

    /// @notice With a duplicate player present, sum(assigned) < sum(rewards) -> memory leak.
    ///         This is the PROOF of the constructor bug; it fails on the current code
    ///         (i.e. the property is broken), and would pass once '=' becomes proper handling
    ///         of duplicates (dedupe or '+=', both guarded by a length check).
    function testFuzz_ConstructorDuplicatePlayerOverwrites(uint256 r) public {
        r = bound(r, 1, 1e18);
        uint256 reward = r;

        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        address[] memory players = new address[](3);
        players[0] = alice;
        players[1] = bob;
        players[2] = alice; // duplicate key

        uint256[] memory rewards = new uint256[](3);
        rewards[0] = reward;
        rewards[1] = reward;
        rewards[2] = reward;

        vm.prank(owner);
        address potAddr = cm.createContest(players, rewards, IERC20(address(token)), reward * 3);

        // bob keeps his; alice's mapping was OVERWRITTEN to only the LAST reward
        uint256 sumAssigned = Pot(potAddr).checkCut(alice) + Pot(potAddr).checkCut(bob);
        uint256 expected = reward * 3;
        // The invariant that SHOULD hold: sum(assigned) == total funded (it does not)
        assertEq(sumAssigned, expected, "constructor dropped reward from duplicate key");
    }
}
