// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.8.39;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract TestToken1 is ERC20 {
    constructor() ERC20("Test Token 1", "TTB") {
        _mint(msg.sender, 1000000 * 10 ** decimals());
    }
}
