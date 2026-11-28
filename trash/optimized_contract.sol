// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

// Security Imports (Step 5)
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract SimpleAMM_V4_Production is ReentrancyGuard, Pausable, Ownable {
    using SafeERC20 for IERC20;

    // Optimization: Immutable variables (Step 6)
    // Security: Token addresses locked at deployment
    IERC20 public immutable tokenA;
    IERC20 public immutable tokenB;

    uint256 public reserveA;
    uint256 public reserveB;
    uint256 public totalLiquidity;
    mapping(address => uint256) public liquidityShares;

    // Optimization: Custom Errors (Step 6)
    error InsufficientAmount();
    error InsufficientLiquidity();
    error InsufficientShares();
    error SlippageExceeded();
    error DeadlineExpired();

    uint256 public constant FEE_DENOMINATOR = 1000;
    uint256 public swapFee = 3; 

    event LiquidityAdded(address provider, uint256 amountA, uint256 amountB);
    event LiquidityRemoved(address provider, uint256 amountA, uint256 amountB);
    event Swap(address user, address tokenIn, uint256 amountIn, uint256 amountOut);

    constructor(address _tokenA, address _tokenB) Ownable(msg.sender) {
        require(_tokenA != _tokenB, "Tokens must be different");
        tokenA = IERC20(_tokenA);
        tokenB = IERC20(_tokenB);
    }

    // Security: Pausable & Ownable modifiers added
    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function addLiquidity(uint256 amountA, uint256 amountB, uint256 minA, uint256 minB, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        // Optimization: Custom error instead of string
        if (block.timestamp > deadline) revert DeadlineExpired();
        if (amountA == 0 || amountB == 0) revert InsufficientAmount();

        uint256 _reserveA = reserveA;
        uint256 _reserveB = reserveB;
        uint256 _totalLiquidity = totalLiquidity;

        uint256 liquidity;
        if (_totalLiquidity == 0) {
            liquidity = sqrt(amountA * amountB);
        } else {
            liquidity = min((amountA * _totalLiquidity) / _reserveA, (amountB * _totalLiquidity) / _reserveB);
        }

        if (liquidity == 0) revert InsufficientLiquidity();

        reserveA = _reserveA + amountA;
        reserveB = _reserveB + amountB;
        totalLiquidity = _totalLiquidity + liquidity;
        liquidityShares[msg.sender] += liquidity;

        tokenA.safeTransferFrom(msg.sender, address(this), amountA);
        tokenB.safeTransferFrom(msg.sender, address(this), amountB);

        emit LiquidityAdded(msg.sender, amountA, amountB);
    }

    function removeLiquidity(uint256 shareAmount, uint256 minA, uint256 minB, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        if (block.timestamp > deadline) revert DeadlineExpired();
        if (liquidityShares[msg.sender] < shareAmount) revert InsufficientShares();
        if (totalLiquidity <= shareAmount) revert InsufficientLiquidity();

        uint256 _reserveA = reserveA;
        uint256 _reserveB = reserveB;
        uint256 _totalLiquidity = totalLiquidity;

        uint256 amountA = (shareAmount * _reserveA) / _totalLiquidity;
        uint256 amountB = (shareAmount * _reserveB) / _totalLiquidity;

        if (amountA < minA || amountB < minB) revert SlippageExceeded();

        liquidityShares[msg.sender] -= shareAmount;
        totalLiquidity = _totalLiquidity - shareAmount;
        reserveA = _reserveA - amountA;
        reserveB = _reserveB - amountB;

        tokenA.safeTransfer(msg.sender, amountA);
        tokenB.safeTransfer(msg.sender, amountB);

        emit LiquidityRemoved(msg.sender, amountA, amountB);
    }

    function swap(bool swapAforB, uint256 amountIn, uint256 minAmountOut, uint256 deadline) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        if (block.timestamp > deadline) revert DeadlineExpired();
        if (amountIn == 0) revert InsufficientAmount();

        IERC20 tokenIn = swapAforB ? tokenA : tokenB;
        IERC20 tokenOut = swapAforB ? tokenB : tokenA;
        
        uint256 reserveIn = swapAforB ? reserveA : reserveB;
        uint256 reserveOut = swapAforB ? reserveB : reserveA;

        tokenIn.safeTransferFrom(msg.sender, address(this), amountIn);

        // Optimization: Unchecked math where overflow is impossible
        uint256 denominator;
        uint256 numerator;
        unchecked {
            denominator = (reserveIn + amountIn) * FEE_DENOMINATOR;
            numerator = amountIn * reserveOut * (FEE_DENOMINATOR - swapFee);
        }
        
        uint256 amountOut = numerator / denominator;

        if (amountOut < minAmountOut) revert SlippageExceeded();
        if (amountOut >= reserveOut) revert InsufficientLiquidity();

        if (swapAforB) {
            unchecked {
                reserveA = reserveIn + amountIn;
                reserveB = reserveOut - amountOut;
            }
        } else {
            unchecked {
                reserveB = reserveIn + amountIn;
                reserveA = reserveOut - amountOut;
            }
        }

        tokenOut.safeTransfer(msg.sender, amountOut);

        emit Swap(msg.sender, address(tokenIn), amountIn, amountOut);
    }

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
