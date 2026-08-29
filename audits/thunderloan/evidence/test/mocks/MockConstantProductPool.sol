// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { ITSwapPool } from "../../src/interfaces/ITSwapPool.sol";

/// @notice Minimal constant-product pool (like the real TSwapPool) whose spot price
///         getPriceOfOnePoolTokenInWeth is derived from live reserves -> flash-manipulable.
///         weth reserves * 1e18 / token reserves = token price in weth (1 pool token = X weth).
contract MockConstantProductPool is ITSwapPool {
    ERC20 public immutable i_token;
    ERC20 public immutable i_weth;
    uint256 public s_reserveToken;
    uint256 public s_reserveWeth;

    event Swap(address sender, uint256 tokenIn, uint256 wethOut);

    constructor(ERC20 token, ERC20 weth, uint256 initialTokenReserve, uint256 initialWethReserve) {
        i_token = token;
        i_weth = weth;
        s_reserveToken = initialTokenReserve;
        s_reserveWeth = initialWethReserve;
    }

    /// @dev price of 1 pool token (=token) in weth: wethReserve * 1e18 / tokenReserve
    function getPriceOfOnePoolTokenInWeth() external view returns (uint256) {
        return (s_reserveWeth * 1e18) / s_reserveToken;
    }

    /// @dev swap token -> weth (sells input token, gains weth). x*y=k.
    ///      Flash-manipulates the spot price used by the ThunderLoan oracle within a tx.
    function swapTokenForWeth(uint256 tokenIn) external returns (uint256 wethOut) {
        uint256 tokenReserveAfter = s_reserveToken + tokenIn;
        uint256 wethReserveAfter = (s_reserveToken * s_reserveWeth) / tokenReserveAfter;
        wethOut = s_reserveWeth - wethReserveAfter;
        s_reserveToken = tokenReserveAfter;
        s_reserveWeth = wethReserveAfter;
        i_token.transferFrom(msg.sender, address(this), tokenIn);
        i_weth.transfer(msg.sender, wethOut);
        emit Swap(msg.sender, tokenIn, wethOut);
    }

    /// @dev swap weth -> token (sells weth, gains token). Buys tokenA, INFLATING its weth price.
    function swapWethForToken(uint256 wethIn) external returns (uint256 tokenOut) {
        uint256 wethReserveAfter = s_reserveWeth + wethIn;
        uint256 tokenReserveAfter = (s_reserveToken * s_reserveWeth) / wethReserveAfter;
        tokenOut = s_reserveToken - tokenReserveAfter;
        s_reserveToken = tokenReserveAfter;
        s_reserveWeth = wethReserveAfter;
        i_weth.transferFrom(msg.sender, address(this), wethIn);
        i_token.transfer(msg.sender, tokenOut);
        emit Swap(msg.sender, wethIn, tokenOut);
    }
}