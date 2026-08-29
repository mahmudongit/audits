// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoanUpgraded } from "../../src/upgradedProtocol/ThunderLoanUpgraded.sol";
import { AssetToken } from "../../src/protocol/AssetToken.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockConstantProductPool } from "../mocks/MockConstantProductPool.sol";
import { MockPoolFactoryReal } from "../mocks/MockPoolFactoryReal.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title v2 flashloan-receiver that also repays (for accounting tests)
contract RepayReceiver {
    IERC20 public token;
    ThunderLoanUpgraded public tl;

    constructor(IERC20 _token, ThunderLoanUpgraded _tl) {
        token = _token;
        tl = _tl;
    }

    function executeOperation(address, uint256 amount, uint256 fee, address, bytes calldata) external returns (bool) {
        token.approve(address(tl), amount + fee);
        tl.repay(token, amount + fee);
        return true;
    }
}

/// @title H5 (accounting drift): claims inflate by `rate*fee/1e18` on each flashloan,
///        backing only by `fee`. Once rate exceeds 1e18 (first fee accrued), every later
///        fee mints phantom LP value -> claims eventually exceed backing (insolvency drift).
contract PocFeeAccountingDrift is Test {
    ThunderLoanUpgraded public thunderLoan;
    ThunderLoanUpgraded public impl;
    MockPoolFactoryReal public factory;
    MockConstantProductPool public pool;
    ERC20Mock public tokenA;
    ERC20Mock public weth;
    AssetToken public asset;
    RepayReceiver public receiver;

    address public constant LP = address(0x9999);

    function setUp() public {
        impl = new ThunderLoanUpgraded();
        factory = new MockPoolFactoryReal();
        weth = new ERC20Mock();
        tokenA = new ERC20Mock();

        pool = new MockConstantProductPool(tokenA, weth, 200_000e18, 200_000_000e18);
        tokenA.mint(address(pool), 200_000e18);
        weth.mint(address(pool), 200_000_000e18);
        factory.createPoolFor(address(tokenA), pool);

        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), "");
        thunderLoan = ThunderLoanUpgraded(address(proxy));
        thunderLoan.initialize(address(factory));
        thunderLoan.setAllowedToken(tokenA, true);
        asset = thunderLoan.getAssetFromToken(tokenA);
        receiver = new RepayReceiver(tokenA, thunderLoan);

        tokenA.mint(LP, 1_000_000e18);
    }

    /// @notice After a few honest full-repaid flash loans at a fixed pool price, total LP claims
    ///         (supply * rate) exceed the underlying actually backing the vault.
    function test_PoC_FeeAccountingDrift_ClaimsExceedBacking() public {
        // LP deposits 100k tokenA
        vm.startPrank(LP);
        tokenA.approve(address(thunderLoan), 1_000_000e18);
        thunderLoan.deposit(tokenA, 100_000e18);
        vm.stopPrank();

        uint256 supply = asset.totalSupply();
        uint256 rate0 = asset.getExchangeRate();
        uint256 claims0 = (supply * rate0) / 1e18;
        uint256 backing0 = tokenA.balanceOf(address(asset));
        emit log_named_uint("claims0", claims0);
        emit log_named_uint("backing0", backing0);

        // Repeated honest flash loans (repaid in full). Allowed size just under backing.
        uint256 loanAmt = 50_000e18;
        for (uint256 i = 0; i < 50; i++) {
            tokenA.mint(address(receiver), 1_000_000e18);
            vm.prank(address(0xdeadbeee));
            thunderLoan.flashloan(address(receiver), tokenA, loanAmt, "");
        }

        uint256 claimsNow = (asset.totalSupply() * asset.getExchangeRate()) / 1e18;
        uint256 backingNow = tokenA.balanceOf(address(asset));
        emit log_named_uint("claimsAfter50Loans", claimsNow);
        emit log_named_uint("backingAfter50Loans", backingNow);
        emit log_named_uint("rate", asset.getExchangeRate());

        // The phantom claims: claims grew by rate*fee each, backing by fee. At rate>1e18 they diverge.
        assertGt(claimsNow, backingNow, "claims must exceed backing after repeated fees (drift)");
    }
}