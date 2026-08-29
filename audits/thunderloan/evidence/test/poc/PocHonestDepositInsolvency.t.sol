// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoan } from "../../src/protocol/ThunderLoan.sol";
import { AssetToken } from "../../src/protocol/AssetToken.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockConstantProductPool } from "../mocks/MockConstantProductPool.sol";
import { MockPoolFactoryReal } from "../mocks/MockPoolFactoryReal.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/// @title PoC: R1 (no-manipulation variant) — honest first deposit on a 1 token = 1000 weth pool
///         turns a 0.3% fee into a 4x rate jump, making the vault instantly insolvent.
contract PocHonestDepositInsolvency is Test {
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
        // 1 tokenA = 1000 weth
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

    function test_PoC_HonestFirstDeposit_4xRate_Insolvent() public {
        // Honest LP deposits 10k tokenA at the market price of 1000 weth/token
        tokenA.mint(lp, 10_000e18);
        vm.startPrank(lp);
        tokenA.approve(address(tl), type(uint256).max);
        tl.deposit(tokenA, 10_000e18);
        vm.stopPrank();

        // mint 10k shares at rate 1e18, then fee = 0.3% of 10M weth value = 30k token units
        // -> newRate = 1e18 * (10k + 30k)/10k = 4e18. NO manipulation, NO swaps anywhere.
        uint256 rate = asset.getExchangeRate();
        assertEq(rate, 4e18, "honest first deposit 4x's the exchange rate at 1000 weth/token");

        // claims = 10k shares * 4e18 / 1e18 = 40k tokenA, but the vault only holds the 10k deposited
        assertEq(tokenA.balanceOf(address(asset)), 10_000e18);
        assertEq((asset.balanceOf(lp) * rate) / 1e18, 40_000e18);

        // redeeming those claims stalls on insufficient vault balance (only 10k exists) -> insolvent
        uint256 shares = asset.balanceOf(lp); // capture BEFORE prank so expectRevert targets the redeem
        vm.startPrank(lp);
        vm.expectRevert(bytes("ERC20: transfer amount exceeds balance"));
        tl.redeem(tokenA, shares);
        vm.stopPrank();
    }
}