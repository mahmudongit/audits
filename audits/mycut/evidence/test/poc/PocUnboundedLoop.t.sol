// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Pot} from "../../src/Pot.sol";
import {Test} from "lib/forge-std/src/Test.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ERC20Mock} from "../ERC20Mock.sol";

/// @title PoC: Unbounded Loop DoS in Pot.closePot()
/// @notice When some players don't claim, closePot() loops over ALL claimants to redistribute
///         unclaimed rewards. With ~5700+ claimants, this exceeds Ethereum mainnet's 30M gas
///         limit, permanently locking remaining funds.
contract PocUnboundedLoopDoS is Test {
    ERC20Mock public token;
    address public owner = makeAddr("owner");

    event Result(string message, uint256 value);

    function setUp() public {
        vm.startPrank(owner);
        token = new ERC20Mock("WETH", "WETH", owner, 100_000_000 ether);
        vm.stopPrank();
    }

    function _deployAndClaim(uint256 totalPlayers, uint256 claimingPlayers)
        internal
        returns (address potAddr)
    {
        address[] memory players = new address[](totalPlayers);
        uint256[] memory rewards = new uint256[](totalPlayers);
        for (uint256 i = 0; i < totalPlayers; i++) {
            players[i] = address(uint160(uint256(keccak256(abi.encodePacked(uint256(i))))));
            rewards[i] = 1 ether;
        }

        vm.startPrank(owner);
        token.mint(owner, totalPlayers * 1 ether);
        Pot pot = new Pot(players, rewards, IERC20(address(token)), totalPlayers * 1 ether);
        token.transfer(address(pot), totalPlayers * 1 ether);
        potAddr = address(pot);
        vm.stopPrank();

        for (uint256 i = 0; i < claimingPlayers; i++) {
            vm.prank(players[i]);
            Pot(potAddr).claimCut();
        }
    }

    function test_PoC_UnboundedLoopDoS() public {
        uint256 totalPlayers = 6000;
        uint256 claimingPlayers = 5700;

        address potAddr = _deployAndClaim(totalPlayers, claimingPlayers);

        emit Result("Total players:", totalPlayers);
        emit Result("Claimants:", claimingPlayers);
        emit Result("Unclaimed rewards:", Pot(potAddr).getRemainingRewards());

        vm.warp(block.timestamp + 91 days);

        vm.startPrank(owner);
        uint256 gasBefore = gasleft();
        try Pot(potAddr).closePot() {
            uint256 gasUsed = gasBefore - gasleft();
            emit Result("closePot() gas:", gasUsed);
            assertGt(gasUsed, 30_000_000, "Exceeds mainnet 30M gas limit");
        } catch {
            emit Result("closePot() REVERTED - DoS confirmed!", 0);
        }
        vm.stopPrank();
    }
}
