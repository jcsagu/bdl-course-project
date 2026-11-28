// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

// V1: Minimal AMM Logic
// Connects to Step 1: Implements x * y = k without security guards
contract AMMContract {
    
    // State Variables representing the liquidity pool reserves
    // Connects to Step 1: These are 'x' and 'y' in the formula
    uint256 public reserve0;
    uint256 public reserve1;
    
    // Mapping to track liquidity provider shares (LP Tokens)
    // Connects to Step 1: Represents ownership of the pool
    mapping(address => uint256) public liquidityShares;
    uint256 public totalLiquidity;

    // Event logs for off-chain tracking
    event LiquidityAdded(address provider, uint256 amountA, uint256 amountB);
    event LiquidityRemoved(address provider, uint256 amountA, uint256 amountB);
    event Swap(address user, address tokenIn, uint256 amountIn, uint256 amountOut);

    // Function to add liquidity
    // Connects to Step 1: Initializes or increases reserves while maintaining ratio
    function addLiquidity(uint256 amountA, uint256 amountB) external {
        require(amountA > 0 && amountB > 0, "Amounts must be > 0");

        // Calculate liquidity shares to mint
        uint256 liquidity;
        if (totalLiquidity == 0) {
            // Initial liquidity: sqrt(amountA * amountB) to prevent price manipulation on start
            liquidity = sqrt(amountA * amountB);
        } else {
            // Subsequent liquidity: proportional to existing reserves
            // min(amountA / reserve0, amountB / reserve1) * totalLiquidity
            liquidity = min((amountA * totalLiquidity) / reserve0, (amountB * totalLiquidity) / reserve1);
        }

        require(liquidity > 0, "Insufficient liquidity minted");

        // Update state
        // Connects to Step 1: Increasing x and y increases the pool size
        reserve0 += amountA;
        reserve1 += amountB;
        totalLiquidity += liquidity;
        liquidityShares[msg.sender] += liquidity;

        // V1 Vulnerability: Using .transfer instead of safe ERC20 calls
        // V1 Vulnerability: No reentrancy guard before state update
        emit LiquidityAdded(msg.sender, amountA, amountB);
    }

    // Function to remove liquidity
    // Connects to Step 1: Burning shares to retrieve proportional reserves
    function removeLiquidity(uint256 shareAmount) external {
        require(liquidityShares[msg.sender] >= shareAmount, "Insufficient shares");
        require(totalLiquidity > shareAmount, "Cannot drain pool");

        // Calculate underlying assets to return
        // Connects to Step 1: Proportional withdrawal based on share / total
        uint256 amountA = (shareAmount * reserve0) / totalLiquidity;
        uint256 amountB = (shareAmount * reserve1) / totalLiquidity;

        // Update state
        liquidityShares[msg.sender] -= shareAmount;
        totalLiquidity -= shareAmount;
        reserve0 -= amountA;
        reserve1 -= amountB;

        // V1 Vulnerability: External call after state change (Reentrancy risk)
        // In V1, we assume native ETH transfer for simplicity of example, 
        // though real AMMs use ERC20 tokens.
        payable(msg.sender).transfer(amountA); 
        payable(msg.sender).transfer(amountB);

        emit LiquidityRemoved(msg.sender, amountA, amountB);
    }

    // Function to swap tokens
    // Connects to Step 1: Maintains k = x * y
    function swap(bool swapAforB, uint256 amountIn) external payable {
        require(amountIn > 0, "Amount in must be > 0");

        uint256 reserveIn;
        uint256 reserveOut;

        if (swapAforB) {
            reserveIn = reserve0;
            reserveOut = reserve1;
            // V1 Vulnerability: No actual token transfer logic implemented for ERC20
            // Assuming native ETH for Token A for simplicity in V1
            require(msg.value == amountIn, "ETH amount mismatch");
            reserve0 += amountIn; 
        } else {
            reserveIn = reserve1;
            reserveOut = reserve0;
            // V1 Vulnerability: No ERC20 transferFrom
            reserve1 += amountIn; 
        }

        // Calculate Output using Constant Product Formula
        // amountOut = (amountIn * reserveOut) / (reserveIn + amountIn)
        // We subtract a 0.3% fee implicitly by not adding it to reserveOut calculation fully
        // Simplified for V1: No fee implementation yet to keep logic bare
        uint256 amountOut = (amountIn * reserveOut) / (reserveIn + amountIn);

        require(amountOut < reserveOut, "Insufficient reserve");

        // Update reserves
        if (swapAforB) {
            reserve1 -= amountOut;
            payable(msg.sender).transfer(amountOut);
        } else {
            reserve0 -= amountOut;
            payable(msg.sender).transfer(amountOut);
        }

        emit Swap(msg.sender, swapAforB ? address(0) : address(0), amountIn, amountOut);
    }

    // Helper functions for math
    function sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a < b) ? a : b;
    }
}
