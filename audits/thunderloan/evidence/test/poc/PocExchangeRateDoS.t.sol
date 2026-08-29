// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoan } from "../../src/protocol/ThunderLoan.sol";
import { ThunderLoanUpgraded } from "../../src/upgradedProtocol/ThunderLoanUpgraded.sol";
import { AssetToken } from "../../src/protocol/AssetToken.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockConstantProductPool } from "../mocks/MockConstantProductPool.sol";
import { MockPoolFactoryReal } from "../mocks/MockPoolFactoryReal.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DummyReceiver {
    function executeOperation(address, uint256, uint256, address, bytes calldata) external pure returns (bool) {
        return true;
    }
}

/// @title PoC: H2 - updateExchangeRate truncation DoS (fee accruals vanish / revert)
/// @notice newExchangeRate = rate * (supply + fee) / supply. When fee/supply is small, integer
///         division rounds such that the quotient equals rate -> reverts ExhangeRateCanOnlyIncrease.
///         So any flash loan whose fee rounds away relative to supply REVERTS => DoS on legit
///         usage AND silently no fee accrues to LPs in the boundary cases.
contract PocExchangeRateDoSCheck is Test {
    ThunderLoan public tlImpl;
    ERC1967Proxy public proxy;
    ThunderLoan public tl;
    AssetToken public asset;
    ERC20Mock public weth;
    ERC20Mock public tokenA;
    MockConstantProductPool public pool;
    MockPoolFactoryReal public factory;

    address owner = makeAddr("owner");
    address lp = makeAddr("lp");

    function setUp() public {
        tlImpl = new ThunderLoan();
        weth = new ERC20Mock();
        tokenA = new ERC20Mock();
        pool = new MockConstantProductPool(tokenA, weth, 200_000e18, 200_000_000e18);
        tokenA.mint(address(pool), 200_000e18);
        weth.mint(address(pool), 200_000_000e18);
        factory = new MockPoolFactoryReal();
        factory.createPoolFor(address(tokenA), pool);
        proxy = new ERC1967Proxy(address(tlImpl), "");
        tl = ThunderLoan(address(proxy));
        tl.initialize(address(factory));
        vm.prank(address(this));
        asset = tl.setAllowedToken(tokenA, true);
    }

    /// @notice Deposit 1 token sells fee rounding. deposit() itself calls updateExchangeRate(fee).
    ///         If the fee rounds to 0 relative to existing supply/rate, deposit REVERTS -> LP DoS.
    function test_PoC_TinyFee_AccrualLoss() public {
        address large = makeAddr("large");
        tokenA.mint(large, 100_000e18);
        vm.startPrank(large);
        tokenA.approve(address(tl), type(uint256).max);
        tl.deposit(tokenA, 100_000e18);
        vm.stopPrank();

        vm.prank(address(this));
        uint256 rateLarge = tl.getAssetFromToken(tokenA).getExchangeRate();
        uint256 supplyLarge = tl.getAssetFromToken(tokenA).totalSupply();

        // fee for a 1-wei borrow on a $1 token:
        uint256 fee = tl.getCalculatedFee(tokenA, 1); // should be 1 * 1e18 / 1e18 * 3e15 / 1e18 = 3 (wei)
        assertEq(fee, 3, "3 wei fee for 1 wei token borrow");

        // newRate = rate * (supply + 3) / supply  -> truncates to rate (3 too small vs supply)
        uint256 newRate = (rateLarge * (supplyLarge + fee)) / supplyLarge;
        assertEq(newRate, rateLarge, "fee rounds away -> exchange rate cannot increase");
    }

    /// @notice Direct flash loan path: the same truncation makes flashloan() REVERT (DoS).
    ///         Backing balance exists, borrower ready to repay, but updateExchangeRate blocks it.
    function test_PoC_SmallFeeFlashLoan_Reverts() public {
        // Fund the AssetToken like a normal LP would
        address lp2 = makeAddr("lp2");
        tokenA.mint(lp2, 100_000e18);
        vm.startPrank(lp2);
        tokenA.approve(address(tl), type(uint256).max);
        tl.deposit(tokenA, 100_000e18);
        vm.stopPrank();

        DummyReceiver r = new DummyReceiver();
        // Borrow 1 wei. fee=3 wei. updateExchangeRate will revert (rate can't increase by 3 wei over 100k token supply).
        vm.expectRevert();
        tl.flashloan(address(r), tokenA, 1, "");
    }
}