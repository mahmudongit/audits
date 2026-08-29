// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice ERC20Mock with configurable decimals (for H-03: USDT/USDC/PAXG are 6-dp).
contract ERC20MockDecimals is ERC20 {
    uint8 private immutable s_decimals;

    constructor(string memory name, string memory symbol, uint8 decimals_) ERC20(name, symbol) {
        s_decimals = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return s_decimals;
    }

    function mint(address account, uint256 amount) external {
        _mint(account, amount);
    }
}

/// @notice Fee-on-transfer ERC20 (1% burned per transfer) mirroring STA-style tokens.
contract CustomERC20Mock is ERC20 {
    uint256 public constant FEE_BPS = 100; // 1%

    constructor() ERC20("CustomERC20Mock", "CE20M") {}

    function decimals() public pure override returns (uint8) {
        return 18;
    }

    function mint(address account, uint256 amount) external {
        _mint(account, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal override {
        uint256 fee = (amount * FEE_BPS) / 10_000;
        _burn(from, fee);
        super._transfer(from, to, amount - fee);
    }
}