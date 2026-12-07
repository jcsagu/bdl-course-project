// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";


/// @title AMM Smart Contract
contract AmmContract is ReentrancyGuard, Pausable, Ownable {
    // ERC20 functions now added to IERC20 tokens
    using SafeERC20 for IERC20;

    // Immutable tokens
    //  4.D : Reserve Definition
    IERC20 public immutable tokenX; // X
    IERC20 public immutable tokenY; // Y

    // State Variables
    //  3.A : Reserve Definition
    uint256 public reserveX; // x
    uint256 public reserveY; // y

    //  3.B : Liquidity and LP mapping
    uint256 public totalLiquidity; // Global  Liquidity
    mapping(address => uint256) public liquidityShares; // Liquidity hash map per account address (LP Shares)

    // Custom Errors
    error InsufficientAmount();
    error InsufficientLiquidity();
    error InsufficientShares();
    error SlippageExceeded();
    error DeadlineExpired();

    // Fee logic variables
    // Report section 4A : Fee logic
    uint256 public constant FEE_DENOMINATOR = 1000; // Fee denominator
    uint256 public swapFee = 3;  // Fee arbitrary value

    // Event logs to track operations
    event LiquidityAdded(address provider, uint256 amountX, uint256 amountY);
    event LiquidityRemoved(address provider, uint256 amountX, uint256 amountY);
    event Swap(address user, address tokenIn, uint256 amountIn, uint256 amountOut);

    // Constructor
    /// @notice Construct contract
    /// @param newTokenX Address for token X
    /// @param newTokenY Address for token Y
    constructor(address newTokenX, address newTokenY) Ownable(msg.sender) {
        require(newTokenX != newTokenY, "Tokens must be different");
        tokenX = IERC20(newTokenX);
        tokenY = IERC20(newTokenY);
    }

    /// @notice Pause contract functionality in case of issues
    function pause() external onlyOwner {
        _pause();
    }

    /// @notice Resume contract functionality
    function unpause() external onlyOwner {
        _unpause();
    }

    // Report section 4B : Reentrancy Prevention
    // Report section 4B : Reentrancy Prevention

    /// @notice 3.C : Liquidity addition
    /// @param amountX Amount designated for tokenA
    /// @param amountY Amount designated for tokenB
    /// @param deadline Request Expiration timestamp
    function addLiquidity(uint256 amountX, uint256 amountY, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        if (block.timestamp > deadline) revert DeadlineExpired(); // Request expiration
        if (amountX == 0 || amountY == 0) revert InsufficientAmount(); // Insufficient Amount

        // Storage cashing for gas optimization
        uint256 cachedReserveX = reserveX; // Reserve X 
        uint256 cachedReserveY = reserveY; // Reserve Y
        uint256 cachedTotalLiquidity = totalLiquidity; // Global Liquidity X

        uint256 liquidity; // Liquidity to be added

        if (cachedTotalLiquidity == 0) {
            liquidity = sqrt(amountX * amountY); // Initial liquidity to prevent price manipulation
        } else {
            liquidity = min(
                (amountX * cachedTotalLiquidity) / cachedReserveX,
                (amountY * cachedTotalLiquidity) / cachedReserveY
            ); // Proportional calculation
        }

        if (liquidity == 0) revert InsufficientLiquidity(); // Empty liquidity prevention

        // State variables update
        reserveX = cachedReserveX + amountX;
        reserveY = cachedReserveY + amountY;
        totalLiquidity = cachedTotalLiquidity + liquidity;
        liquidityShares[msg.sender] += liquidity;

        // Token transfer to one account address to another
        tokenX.safeTransferFrom(msg.sender, address(this), amountX);
        tokenY.safeTransferFrom(msg.sender, address(this), amountY);

        // Logger
        emit LiquidityAdded(msg.sender, amountX, amountY);
    }

    /// @notice 3.D : Liquidity retrieval
    /// @param shareAmount Amount to retrieve in liquidity
    /// @param minX Minimum amount to retrieve from reserveX
    /// @param minY Minimum amount to retrieve from reserveY
    /// @param deadline Request Expiration timestamp
    function removeLiquidity(uint256 shareAmount, uint256 minX, uint256 minY, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        if (block.timestamp > deadline) revert DeadlineExpired(); // Request expiration
        if (liquidityShares[msg.sender] < shareAmount) revert InsufficientShares(); // Insufficient liquidity per sender
        if (totalLiquidity <= shareAmount) revert InsufficientLiquidity(); // Empty liquidity prevention

        // Storage cashing for gas optimization
        uint256 cachedReserveX = reserveX; // Reserve X 
        uint256 cachedReserveY = reserveY; // Reserve Y
        uint256 cachedTotalLiquidity = totalLiquidity; // Global Liquidity X

        // Calculating the corresponding value for each token
        uint256 amountX = (shareAmount * cachedReserveX) / cachedTotalLiquidity;
        uint256 amountY = (shareAmount * cachedReserveY) / cachedTotalLiquidity;

        if (amountX < minX || amountY < minY) revert SlippageExceeded(); // Token value limitation

        // State variables update
        liquidityShares[msg.sender] -= shareAmount;
        totalLiquidity = cachedTotalLiquidity - shareAmount;
        reserveX = cachedReserveX - amountX;
        reserveY = cachedReserveY - amountY;

        // Token transfer to sender account
        tokenX.safeTransfer(msg.sender, amountX);
        tokenY.safeTransfer(msg.sender, amountY);

        // Logger
        emit LiquidityRemoved(msg.sender, amountX, amountY);
    }

    /// @notice 3.E : Swap or Trade
    /// @param swapXforY Boolean flag to indicate swap direction between tokens
    /// @param amountIn  Amount to move from origin token
    /// @param minAmountOut Minimum amount to retrieve in the target token
    /// @param deadline Request Expiration timestamp
    function swap(bool swapXforY, uint256 amountIn, uint256 minAmountOut, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        if (block.timestamp > deadline) revert DeadlineExpired();
        if (amountIn == 0) revert InsufficientAmount();

        IERC20 tokenIn = swapXforY ? tokenX : tokenY;
        IERC20 tokenOut = swapXforY ? tokenY : tokenX;
        
        uint256 reserveIn = swapXforY ? reserveX : reserveY;
        uint256 reserveOut = swapXforY ? reserveY : reserveX;

        tokenIn.safeTransferFrom(msg.sender, address(this), amountIn);

        // 4.A Fee logic
        uint256 numerator;
        uint256 denominator;
        unchecked {
            numerator = amountIn * reserveOut * (FEE_DENOMINATOR - swapFee);
            denominator = (reserveIn + amountIn) * FEE_DENOMINATOR;
        }
        
        uint256 amountOut = numerator / denominator;

        if (amountOut < minAmountOut) revert SlippageExceeded();
        if (amountOut >= reserveOut) revert InsufficientLiquidity();

        if (swapXforY) {
            unchecked {
                reserveX = reserveIn + amountIn;
                reserveY = reserveOut - amountOut;
            }
        } else {
            unchecked {
                reserveY = reserveIn + amountIn;
                reserveX = reserveOut - amountOut;
            }
        }

        tokenOut.safeTransfer(msg.sender, amountOut);

        emit Swap(msg.sender, address(tokenIn), amountIn, amountOut);
    }

    /// @notice Auxiliary square root function
    /// @param y number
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

    /// @notice Auxiliary minimum function
    /// @param a number1
    /// @param b number2
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a < b) ? a : b;
    }
}
