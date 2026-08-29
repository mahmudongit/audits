// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { MockConstantProductPool } from "./MockConstantProductPool.sol";
import { IPoolFactory } from "../../src/interfaces/IPoolFactory.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Factory that registers a real (manipulable) constant-product pool per token.
contract MockPoolFactoryReal is IPoolFactory {
    mapping(address token => address pool) private s_pools;

    function createPool(MockConstantProductPool pool) external returns (address) {
        s_pools[address(pool.i_token())] = address(pool);
        return address(pool);
    }

    function createPoolFor(address token, MockConstantProductPool pool) external {
        s_pools[token] = address(pool);
    }

    function getPool(address tokenAddress) external view returns (address) {
        return s_pools[tokenAddress];
    }
}