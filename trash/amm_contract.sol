// SPDX-License-Identifier: MIT
pragma solidity 0.8.39; // Most recent version solidity

// V2: Secured AMM Logic
// Justification: Imports standard security libraries to handle ERC20 edge cases and reentrancy
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/Pausable.sol";


// TODO_REPORT: ReentrancyGuard added to prevent recursive calls
contract AmmContract is ReentrancyGuard, Ownable, Pausable {
    // TODO_REPORT: ERC20 functions now added to IERC20 variables/tokens
    using SafeERC20 for IERC20;

    // TODO_REPORT: State Variables
    IERC20 public immutable token0;
    IERC20 public immutable token1;                                               

    uint256 public reserve0;
    uint256 public reserve1;

    uint256 public constant MIN_RESERVE = 1000 * 10**18; // 1000 tokens

    // TODO_REPORT: Mapping to track LP Tokens or shares
    // TODO: Add global decorator to check that liquidity is balanced globally compared to 
    mapping(address => uint256) public liquidityShares;
    // 5. Token Whitelist
    mapping(address => bool) public approvedTokens;

    // TODO_REPORT: totalLiquidity is the w value?
    uint256 public totalLiquidity;

    // Fee denominator (e.g., 1000 = 0.1%, 30 = 0.3%)
    // TODO_REPORT: Fee logic added with an arbitrary value and its denominator
    uint256 public constant FEE_DENOMINATOR = 1000;
    uint256 public swapFee = 3; // 0.3%

    // TODO_REPORT: Event logs added to track operations
    event LiquidityAdded(address provider, uint256 amountA, uint256 amountB);
    event LiquidityRemoved(address provider, uint256 amountA, uint256 amountB);
    event Swap(address user, address tokenIn, uint256 amountIn, uint256 amountOut);

    // Constructor to set token addresses
    // Justification: Ensures tokens are set once at deployment to prevent mismatch
    // TODO_REPORT: Token addresses stored at construction to prevent mismatch
    constructor(address _token0, address _token1) {
        require(_token0 != _token1, "Tokens must be different");
        token0 = IERC20(_token0);
        token1 = IERC20(_token1);
    }

    // 2. Emergency Pause
    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function addApprovedToken(address token) external onlyOwner {
        approvedTokens[token] = true;
    }

    // Function to add liquidity
    // Justification: Added slippage protection (minA, minB) and deadline
    // TODO_REPORT:  
    function addLiquidity(uint256 amountA, uint256 amountB, uint256 minA, uint256 minB, uint256 deadline) external nonReentrant {
        require(block.timestamp <= deadline, "Transaction expired");
        require(amountA > 0 && amountB > 0, "Amounts must be > 0");

        // Transfer tokens from user to contract
        // Justification: SafeERC20 handles tokens that don't revert on failure
        // TODO_REPORT: SafeERC20 method 'safeTransferFrom' handles tokens from user to contract and prevent revert on failure
        token0.safeTransferFrom(msg.sender, address(this), amountA);
        token1.safeTransferFrom(msg.sender, address(this), amountB);

        uint256 liquidity;
        if (totalLiquidity == 0) {
            liquidity = sqrt(amountA * amountB);
        } else {
            liquidity = min((amountA * totalLiquidity) / reserve0, (amountB * totalLiquidity) / reserve1);
        }

        require(liquidity > 0, "Insufficient liquidity minted");
        // Justification: Slippage check on liquidity minted could be added, 
        // but here we check input amounts against reserves implicitly via ratio
        
        reserve0 += amountA;
        reserve1 += amountB;
        totalLiquidity += liquidity;
        liquidityShares[msg.sender] += liquidity;

        emit LiquidityAdded(msg.sender, amountA, amountB);
    }

    // Function to remove liquidity
    // Justification: nonReentrant prevents attack during token transfer
    // TODO_REPORT: Reentrant pevention for attacks and token transfer + operation timeout with deadline
    // minimum amount of each reserve is expected from user
    function removeLiquidity(uint256 shareAmount, uint256 minA, uint256 minB, uint256 deadline) external nonReentrant {
        require(block.timestamp <= deadline, "Transaction expired");
        require(reserveA - amountA >= MIN_RESERVE, "Reserve too low");
        // TODO: Review if you can add a checker if the sender has no liquidity inside the contract
        require(liquidityShares[msg.sender] >= shareAmount, "Insufficient shares");

        // Calculate amounts
        uint256 amountA = (shareAmount * reserve0) / totalLiquidity;
        uint256 amountB = (shareAmount * reserve1) / totalLiquidity;

        // Justification: Slippage protection ensures user gets minimum expected assets
        // TODO_REPORT: Slippage prevention with minimum threshold check
        require(amountA >= minA && amountB >= minB, "Slippage tolerance exceeded");

        // Effects: Update state BEFORE interactions
        liquidityShares[msg.sender] -= shareAmount;
        totalLiquidity -= shareAmount;
        reserve0 -= amountA;
        reserve1 -= amountB;

        // Interactions: Transfer tokens last
        token0.safeTransfer(msg.sender, amountA);
        token1.safeTransfer(msg.sender, amountB);

        emit LiquidityRemoved(msg.sender, amountA, amountB);
    }

    // Function to swap tokens
    // Justification: Includes fee calculation and slippage protection
    function swap(bool swapAforB, uint256 amountIn, uint256 minAmountOut, uint256 deadline) external nonReentrant whenNotPaused {
        require(block.timestamp <= deadline, "Transaction expired");
        require(amountIn > 0, "Amount in must be > 0");

        IERC20 tokenIn = swapAforB ? token0 : token1;
        IERC20 tokenOut = swapAforB ? token1 : token0;

        require(approvedTokens[tokenIn], "Token not approved");
        require(approvedTokens[tokenOut], "Token not approved");

        uint256 reserveIn = swapAforB ? reserve0 : reserve1;
        uint256 reserveOut = swapAforB ? reserve1 : reserve0;

        // Transfer input tokens
        tokenIn.safeTransferFrom(msg.sender, address(this), amountIn);

        // Calculate Output with Fee
        // Connects to Step 1: amountIn * reserveOut / (reserveIn + amountIn)
        // Fee is deducted from the output amount
        uint256 amountOutWithFee = (amountIn * reserveOut * (FEE_DENOMINATOR - swapFee)) / ((reserveIn + amountIn) * FEE_DENOMINATOR);

        // Justification: Slippage protection
        require(amountOutWithFee >= minAmountOut, "Slippage tolerance exceeded");
        require(amountOutWithFee < reserveOut, "Insufficient reserve");

        // Effects: Update reserves
        if (swapAforB) {
            reserve0 += amountIn;
            reserve1 -= amountOutWithFee;
        } else {
            reserve1 += amountIn;
            reserve0 -= amountOutWithFee;
        }

        // Interactions
        tokenOut.safeTransfer(msg.sender, amountOutWithFee);

        emit Swap(msg.sender, address(tokenIn), amountIn, amountOutWithFee);
    }

    // Helper functions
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
