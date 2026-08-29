// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

contract FeeOnTransferERC20 {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    uint256 public totalSupply;
    uint256 public feePercent;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory _name, string memory _symbol, uint256 _feePercent) {
        name = _name;
        symbol = _symbol;
        feePercent = _feePercent;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        uint256 fee = amount * feePercent / 100;
        uint256 netAmount = amount - fee;
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += netAmount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (allowance[from][msg.sender] < amount) {
            return false;
        }
        allowance[from][msg.sender] -= amount;
        uint256 fee = amount * feePercent / 100;
        uint256 netAmount = amount - fee;
        balanceOf[from] -= amount;
        balanceOf[to] += netAmount;
        return true;
    }
}
