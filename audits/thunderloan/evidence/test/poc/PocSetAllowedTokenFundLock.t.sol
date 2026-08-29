// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoan } from "../../src/protocol/ThunderLoan.sol";
import { AssetToken } from "../../src/protocol/AssetToken.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockConstantProductPool } from "../mocks/MockConstantProductPool.sol";
import { MockPoolFactoryReal } from "../mocks/MockPoolFactoryReal.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/// @title PoC: setAllowedToken(false) permanently locks LP principal; re-allow forks to an empty pool
/// @notice Disallowing a token deletes the mapping entry but the AssetToken contract (and its vault
///         balance) stays. redeem() follows the CURRENT mapping -> reverts NotAllowedToken, and LPs'
///         shares live in the now-unreachable contract. Re-allowing creates a NEW empty AssetToken,
///         orphaning the old vault's funds forever (no withdrawal path exists anywhere).
contract PocSetAllowedTokenFundLock is Test {
    ThunderLoan public tl;
    AssetToken public asset;
    ERC20Mock public weth;
    ERC20Mock public tokenA;
    MockConstantProductPool public pool;
    MockPoolFactoryReal public factory;

    address lp = makeAddr("lp");

    function setUp() public {
        ThunderLoan tlImpl = new ThunderLoan();
        weth = new ERC20Mock();
        tokenA = new ERC20Mock();
        pool = new MockConstantProductPool(tokenA, weth, 200_000e18, 200_000_000e18);
        tokenA.mint(address(pool), 200_000e18);
        weth.mint(address(pool), 200_000_000e18);
        factory = new MockPoolFactoryReal();
        factory.createPoolFor(address(tokenA), pool);
        ERC1967Proxy proxy = new ERC1967Proxy(address(tlImpl), "");
        tl = ThunderLoan(address(proxy));
        tl.initialize(address(factory));
        vm.prank(address(this));
        asset = tl.setAllowedToken(tokenA, true);
    }

    function test_PoC_Disallow_LocksLPFundsPermanently() public {
        // LP supplies 10k tokenA
        tokenA.mint(lp, 10_000e18);
        vm.startPrank(lp);
        tokenA.approve(address(tl), type(uint256).max);
        tl.deposit(tokenA, 10_000e18);
        vm.stopPrank();
        address oldVault = address(asset);
        assertEq(tokenA.balanceOf(oldVault), 10_000e18);

        // Owner disallows the token (a normal admin action, e.g. de-listing)
        vm.prank(address(this));
        tl.setAllowedToken(tokenA, false);

        // LPs can no longer redeem: ThunderLoan__NotAllowedToken
        vm.expectRevert();
        vm.prank(lp);
        tl.redeem(tokenA, type(uint256).max);

        // Re-allowing "fixes" the market but forks to a brand-new empty AssetToken
        vm.prank(address(this));
        AssetToken newAsset = tl.setAllowedToken(tokenA, true);
        assertTrue(address(newAsset) != oldVault);
        assertEq(newAsset.totalSupply(), 0);

        // The old vault keeps the 10k tokenA; those funds are unreachable forever
        // (redeem() only resolves through the CURRENT mapping, and AssetToken has no
        // public/onlyThunderLoan withdraw path that can reach the orphaned address).
        assertEq(tokenA.balanceOf(oldVault), 10_000e18);
        assertEq(asset.balanceOf(lp), 10_000e18, "LP still holds phantom shares in the orphaned pool");
        // LPs' shares in the NEW pool are zero -> no alternative path to the old funds
        assertEq(newAsset.balanceOf(lp), 0);
    }
}