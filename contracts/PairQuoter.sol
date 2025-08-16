// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./interfaces/IUniswapV2.sol";

/**
 * @title PairQuoter
 * @notice Reads reserves from pairs and computes optimal token ratios for deposits
 * @dev Does not use external oracles, relies purely on DEX state
 */
contract PairQuoter is Ownable {
    uint256 public constant PRECISION = 1e18;
    
    struct QuoteResult {
        uint256 amountA;
        uint256 amountB;
        uint256 priceAPerB;
        uint256 priceBPerA;
        uint256 totalValueInA;
        uint256 totalValueInB;
    }
    
    event QuoteCalculated(
        address indexed pair,
        uint256 amountA,
        uint256 amountB,
        uint256 priceAPerB
    );
    
    constructor() Ownable(msg.sender) {}
    
    /**
     * @notice Get optimal amounts for a 50/50 deposit based on current reserves
     * @param pair Uniswap V2 pair address
     * @param depositAmount Total value to deposit (in tokenA terms)
     * @return result Quote result with optimal amounts
     */
    function getOptimalDeposit(
        address pair,
        uint256 depositAmount
    ) external view returns (QuoteResult memory result) {
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(pair).getReserves();
        require(reserve0 > 0 && reserve1 > 0, "PairQuoter: Empty reserves");
        
        // Calculate price ratios
        result.priceAPerB = (uint256(reserve1) * PRECISION) / uint256(reserve0);
        result.priceBPerA = (uint256(reserve0) * PRECISION) / uint256(reserve1);
        
        // For 50/50 value split:
        // ValueA = ValueB
        // amountA * 1 = amountB * priceB (in terms of A)
        // amountA = amountB * (reserve0 / reserve1)
        // Total = amountA + amountB * priceB
        // Total = amountA + amountA / (reserve0 / reserve1)
        // Total = amountA * (1 + reserve1/reserve0)
        
        uint256 denominator = PRECISION + result.priceAPerB;
        result.amountA = (depositAmount * PRECISION) / denominator;
        result.amountB = (result.amountA * result.priceAPerB) / PRECISION;
        
        result.totalValueInA = depositAmount;
        result.totalValueInB = (depositAmount * result.priceBPerA) / PRECISION;
        
        return result;
    }
    
    /**
     * @notice Get optimal amounts for balanced deposit with specific token amounts
     * @param pair Uniswap V2 pair address
     * @param amountADesired Desired amount of token A
     * @param amountBDesired Desired amount of token B
     * @return amountA Actual amount of token A to use
     * @return amountB Actual amount of token B to use
     */
    function getOptimalAmounts(
        address pair,
        uint256 amountADesired,
        uint256 amountBDesired
    ) external view returns (uint256 amountA, uint256 amountB) {
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(pair).getReserves();
        require(reserve0 > 0 && reserve1 > 0, "PairQuoter: Empty reserves");
        
        uint256 amountBOptimal = (amountADesired * uint256(reserve1)) / uint256(reserve0);
        
        if (amountBOptimal <= amountBDesired) {
            return (amountADesired, amountBOptimal);
        } else {
            uint256 amountAOptimal = (amountBDesired * uint256(reserve0)) / uint256(reserve1);
            assert(amountAOptimal <= amountADesired);
            return (amountAOptimal, amountBDesired);
        }
    }
    
    /**
     * @notice Calculate how much of tokenB you need for a given amount of tokenA
     * @param pair Uniswap V2 pair address
     * @param amountA Amount of token A
     * @return amountB Required amount of token B
     */
    function quoteSingleSide(
        address pair,
        uint256 amountA,
        bool isToken0
    ) external view returns (uint256 amountB) {
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(pair).getReserves();
        require(reserve0 > 0 && reserve1 > 0, "PairQuoter: Empty reserves");
        
        if (isToken0) {
            amountB = (amountA * uint256(reserve1)) / uint256(reserve0);
        } else {
            amountB = (amountA * uint256(reserve0)) / uint256(reserve1);
        }
    }
    
    /**
     * @notice Get current price ratios and reserves
     * @param pair Uniswap V2 pair address
     * @return reserve0 Reserve of token0
     * @return reserve1 Reserve of token1
     * @return price0Per1 Price of token0 in terms of token1
     * @return price1Per0 Price of token1 in terms of token0
     */
    function getPairInfo(address pair) external view returns (
        uint256 reserve0,
        uint256 reserve1,
        uint256 price0Per1,
        uint256 price1Per0
    ) {
        (uint112 r0, uint112 r1,) = IUniswapV2Pair(pair).getReserves();
        reserve0 = uint256(r0);
        reserve1 = uint256(r1);
        
        require(reserve0 > 0 && reserve1 > 0, "PairQuoter: Empty reserves");
        
        price0Per1 = (reserve1 * PRECISION) / reserve0;
        price1Per0 = (reserve0 * PRECISION) / reserve1;
    }
    
    /**
     * @notice Calculate impermanent loss for a position
     * @param initialPrice0Per1 Initial price ratio when position was opened
     * @param currentPrice0Per1 Current price ratio
     * @return ilPercentage Impermanent loss as percentage (100 = 1%)
     */
    function calculateImpermanentLoss(
        uint256 initialPrice0Per1,
        uint256 currentPrice0Per1
    ) external pure returns (uint256 ilPercentage) {
        if (initialPrice0Per1 == currentPrice0Per1) {
            return 0;
        }
        
        // Calculate price ratio change
        uint256 priceRatio;
        if (currentPrice0Per1 > initialPrice0Per1) {
            priceRatio = (currentPrice0Per1 * PRECISION) / initialPrice0Per1;
        } else {
            priceRatio = (initialPrice0Per1 * PRECISION) / currentPrice0Per1;
        }
        
        // IL formula: 2 * sqrt(priceRatio) / (1 + priceRatio) - 1
        // Simplified calculation using approximation
        // This is a simplified version - for production, use a more accurate sqrt implementation
        uint256 sqrtRatio = sqrt(priceRatio);
        uint256 numerator = 2 * sqrtRatio * PRECISION;
        uint256 denominator = PRECISION + priceRatio;
        uint256 currentValue = numerator / denominator;
        
        if (currentValue >= PRECISION) {
            ilPercentage = 0;
        } else {
            ilPercentage = ((PRECISION - currentValue) * 10000) / PRECISION;
        }
    }
    
    /**
     * @notice Get amounts needed for single-sided deposit
     * @param pair Uniswap V2 pair address
     * @param tokenIn Address of input token
     * @param amountIn Amount of input token
     * @return swapAmount Amount to swap
     * @return amountA Final amount of token A
     * @return amountB Final amount of token B
     */
    function getSingleSidedDepositAmounts(
        address pair,
        address tokenIn,
        uint256 amountIn
    ) external view returns (
        uint256 swapAmount,
        uint256 amountA,
        uint256 amountB
    ) {
        address token0 = IUniswapV2Pair(pair).token0();
        address token1 = IUniswapV2Pair(pair).token1();
        require(tokenIn == token0 || tokenIn == token1, "PairQuoter: Invalid token");
        
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(pair).getReserves();
        require(reserve0 > 0 && reserve1 > 0, "PairQuoter: Empty reserves");
        
        // Optimal swap amount calculation for single-sided deposit
        // This is a simplified version - production should use exact math
        bool isToken0 = tokenIn == token0;
        
        if (isToken0) {
            // Swapping token0 for token1
            swapAmount = getOptimalSwapAmount(amountIn, uint256(reserve0), uint256(reserve1));
            amountA = amountIn - swapAmount;
            // Calculate output using constant product formula
            uint256 amountOut = getAmountOut(swapAmount, uint256(reserve0), uint256(reserve1));
            amountB = amountOut;
        } else {
            // Swapping token1 for token0
            swapAmount = getOptimalSwapAmount(amountIn, uint256(reserve1), uint256(reserve0));
            amountB = amountIn - swapAmount;
            // Calculate output using constant product formula
            uint256 amountOut = getAmountOut(swapAmount, uint256(reserve1), uint256(reserve0));
            amountA = amountOut;
        }
    }
    
    /**
     * @notice Calculate optimal swap amount for single-sided deposit
     * @dev Uses quadratic formula to find optimal swap amount
     */
    function getOptimalSwapAmount(
        uint256 amountIn,
        uint256 reserveIn,
        uint256 reserveOut
    ) private pure returns (uint256) {
        // Simplified calculation - for production use exact math
        // Optimal swap ≈ amountIn / 2 * (1 - reserveOut / (reserveIn + amountIn))
        uint256 halfAmount = amountIn / 2;
        uint256 adjustedReserveIn = reserveIn + amountIn;
        uint256 ratio = (reserveOut * PRECISION) / adjustedReserveIn;
        
        if (ratio >= PRECISION) {
            return halfAmount;
        }
        
        uint256 adjustment = (halfAmount * ratio) / PRECISION;
        return halfAmount - adjustment;
    }
    
    /**
     * @notice Calculate output amount for a swap
     * @dev Uses constant product formula with 0.3% fee
     */
    function getAmountOut(
        uint256 amountIn,
        uint256 reserveIn,
        uint256 reserveOut
    ) private pure returns (uint256) {
        uint256 amountInWithFee = amountIn * 997;
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = (reserveIn * 1000) + amountInWithFee;
        return numerator / denominator;
    }
    
    /**
     * @notice Simple square root function
     * @dev Babylonian method - for production use a more optimized version
     */
    function sqrt(uint256 x) private pure returns (uint256) {
        if (x == 0) return 0;
        
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        
        return y;
    }
}