// SPDX-License-Identifier: GPL-3.0
pragma solidity 0.8.39;

// Import standard ERC20 implementation
// Justification: Prevents reinventing the wheel and ensures standard compliance
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract TestToken0 is ERC20 {
    // Constructor mints initial supply to the deployer
    // Justification: Provides liquidity for testing without needing a faucet for tokens
    constructor() ERC20("Test Token 0", "TTA") {
        _mint(msg.sender, 1000000 * 10 ** decimals());
    }
}
