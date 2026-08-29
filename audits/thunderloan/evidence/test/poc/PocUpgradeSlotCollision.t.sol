// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoan } from "../../src/protocol/ThunderLoan.sol";
import { ThunderLoanUpgraded } from "../../src/upgradedProtocol/ThunderLoanUpgraded.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockTSwapPool } from "../mocks/MockTSwapPool.sol";
import { MockPoolFactory } from "../mocks/MockPoolFactory.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/// @title PoC: H3 - Upgrade storage-slot collision makes flash-loan fee 100% after upgrade
/// @notice ThunderLoan v1 stored `s_feePrecision` at slot4 and `s_flashLoanFee` at slot5.
///         ThunderLoanUpgraded removes `s_feePrecision` (now a constant), so `s_flashLoanFee`
///         SHIFTS into slot4, which still holds the OLD value 1e18 (fee precision).
///         Result: after upgrade, getFee() returns 1e18 (a 100% fee) instead of 3e15 (0.3%),
///         and getCalculatedFee returns the FULL borrowed value as fee. initialize() cannot
///         re-run (already-initialized guard) -> every flash loan becomes 100% fee until
///         the owner manually calls updateFlashLoanFee.
contract PocUpgradeSlotCollision is Test {
    ThunderLoan public tlImplV1;
    ThunderLoanUpgraded public tlImplV2;
    MockPoolFactory public poolFactory;
    ERC1967Proxy public proxy;
    ThunderLoan public thunderLoan;
    ERC20Mock public weth;
    ERC20Mock public tokenA;
    uint256 constant FEE_PRECISION_OLD_BEING_READ = 1e18;

    function setUp() public {
        // Deploy implementation + proxy (same as BaseTest)
        tlImplV1 = new ThunderLoan();
        poolFactory = new MockPoolFactory();
        weth = new ERC20Mock();
        tokenA = new ERC20Mock();
        poolFactory.createPool(address(tokenA));
        proxy = new ERC1967Proxy(address(tlImplV1), "");
        thunderLoan = ThunderLoan(address(proxy));
        thunderLoan.initialize(address(poolFactory));
    }

    function test_PoC_UpgradeCollision_100PercentFee() public {
        // Sanity: before upgrade, fee is 0.3%
        assertEq(thunderLoan.getFee(), 3e15, "v1 fee should be 3e15");

        // Deploy v2 implementation and upgrade the proxy
        tlImplV2 = new ThunderLoanUpgraded();
        vm.prank(thunderLoan.owner());
        thunderLoan.upgradeTo(address(tlImplV2));

// v2's `s_flashLoanFee` now reads slot4, which still contains v1's s_feePrecision = 1e18
        uint256 feeAfterUpgrade = thunderLoan.getFee();
        assertEq(feeAfterUpgrade, 1e18, "s_flashLoanFee collided with stale s_feePrecision (1e18)");

        // Now getCalculatedFee returns the FULL borrowed value (100% fee)
        uint256 borrowAmount = 100e18;
        uint256 computedFee = ThunderLoanUpgraded(address(proxy)).getCalculatedFee(tokenA, borrowAmount);
        assertEq(computedFee, borrowAmount, "fee == full borrow value after collision");
    }
}