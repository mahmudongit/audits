// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { Test } from "forge-std/Test.sol";
import { ThunderLoan } from "../../src/protocol/ThunderLoan.sol";
import { ERC20MockDecimals } from "../mocks/FeeTokenMocks.sol";
import { MockConstantProductPool } from "../mocks/MockConstantProductPool.sol";
import { MockPoolFactoryReal } from "../mocks/MockPoolFactoryReal.sol";
import { ERC1967Proxy } from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/// @title PoC (H-03): getCalculatedFee breaks the "0.3% of value" invariant for non-standard tokens
/// @notice  getCalculatedFee = amount * P * 3e15 / 1e36
///          correct 0.3%-of-value fee (in borrowed-token units) = 0.003 * amount
///          => actual == correct * (P / 1e18). The quoted 0.3% only holds when the pool's
///          price feed P == 1e18. A realistic pool stores reserves in each token's own
///          decimals, so P != 1e18 and the fee is off by the full decimal spread:
///             - USDT-style 6-dec pool (P ~= 1e30): fee = ~1e12x the quoted 0.3%,
///               exceeding the entire principal -> repayment impossible / rate collapse.
///             - cheap 6-dec pool (P < 1e18): fee truncates to ~0 -> LPs earn nothing.
/// @notice  Also asserts L-01: fee rounds to 0 for small / cheap amounts.
contract PocFeeDenominationLowDecimals is Test {
    ThunderLoan public tl;
    ERC20MockDecimals public usdt;   // 6-dec, realistic layout  -> P ~ 1e30
    ERC20MockDecimals public cheap6; // 6-dec, cheap (P < 1e18)
    ERC20MockDecimals public weth;   // 18-dec
    MockPoolFactoryReal public factory;

    function setUp() public {
        weth = new ERC20MockDecimals("WETH", "WETH", 18);
        usdt = new ERC20MockDecimals("USDT", "USDT", 6);
        cheap6 = new ERC20MockDecimals("CHEAP", "CHEAP", 6);
        assertEq(usdt.decimals(), 6);

        factory = new MockPoolFactoryReal();

        // realistic USDT pool: 4000 USDT : 4000 weth (reserves in own decimals)
        MockConstantProductPool usdtPool = new MockConstantProductPool(usdt, weth, 4000e6, 4000e18);
        usdt.mint(address(usdtPool), 4000e6);
        weth.mint(address(usdtPool), 4000e18);
        factory.createPoolFor(address(usdt), usdtPool); // P = 4000e18*1e18/4000e6 = 1e30

        // cheap 6-dec pool: 4e12 units : 4e6 weth-wei  -> P = 1e12 (< 1e18)
        MockConstantProductPool cheapPool = new MockConstantProductPool(cheap6, weth, 4e12, 4e6);
        cheap6.mint(address(cheapPool), 4e12);
        weth.mint(address(cheapPool), 4e6);
        factory.createPoolFor(address(cheap6), cheapPool); // P = 4e6*1e18/4e12 = 1e12

        ThunderLoan tlImpl = new ThunderLoan();
        ERC1967Proxy proxy = new ERC1967Proxy(address(tlImpl), "");
        tl = ThunderLoan(address(proxy));
        tl.initialize(address(factory));
    }

    function test_PoC_USDTBroad_FeeIs1e12xQuotedZeroThreePercent() public {
        uint256 price = usdtPoolPrice(address(usdt));
        assertEq(price, 1e30, "USDT pool spot price");

        uint256 correct = (2000e6 * 3) / 1000; // 0.3% of a 2000-USDT loan in USDT units
        uint256 actual = tl.getCalculatedFee(usdt, 2000e6);
        emit log_named_uint("correct 0.3% fee (USDT units)", correct);
        emit log_named_uint("getCalculatedFee (USDT units)", actual);

        // invariant: actual == correct * (P / 1e18)
        assertEq(actual, (correct * price) / 1e18, "fee = 0.3% * amount * P/1e18");
        // consequence: fee >> principal -> borrower can never repay the loan
        assertGt(actual, 2000e6 * 1e9, "6-dec pool fee ~1e12x too high");
        assertGt(actual, 2000e6, "fee exceeds principal: USDT flash loans are unusable");
    }

    function test_PoC_Cheap6Dec_FeeIsNearZero() public {
        uint256 price = tl.getPriceInWeth(address(cheap6));
        assertEq(price, 1e12, "cheap token pool spot price");

        uint256 correct = (1000e6 * 3) / 1000; // 0.3% of a $1000 loan in token units
        uint256 actual = tl.getCalculatedFee(cheap6, 1000e6);
        emit log_named_uint("correct 0.3% fee (units)", correct);
        emit log_named_uint("getCalculatedFee (units)", actual);

        assertEq(actual, (correct * price) / 1e18, "fee = 0.3% * amount * P/1e18");
        assertLt(actual, 10, "cheap 6-dec token: fee truncates to ~0 -> LPs earn nothing");
    }

    function test_PoC_L01_FeeRoundsToZero() public {
        // truncation: amount * 1e12 * 3e15 / 1e36 = amount*3e-9 -> 0 up to ~333,333,333 units
        assertEq(tl.getCalculatedFee(cheap6, 333), 0, "L-01: tiny amount -> fee 0");
        assertEq(tl.getCalculatedFee(cheap6, 1_000_000_000), 3, "boundary sanity");
    }

    function usdtPoolPrice(address token) internal view returns (uint256) {
        return tl.getPriceInWeth(token);
    }
}