// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "./IStrategy.sol";
import "./SwapAdapter.sol";
import "./PriceGuard.sol";
import "./interfaces/IUniswapV2.sol";

interface IALMVault {
    function lpToken() external view returns (address);
    function dexRouter() external view returns (IUniswapV2Router);
    function token0() external view returns (address);
    function token1() external view returns (address);
    function swapAdapter() external view returns (SwapAdapter);
    function priceGuard() external view returns (PriceGuard);
}

/**
 * @title DynamicRebalanceStrategy
 * @notice Dynamic rebalancing strategy that adapts to market conditions
 * @dev Adjusts target ratios based on price trends and volatility
 */
contract DynamicRebalanceStrategy is IStrategy, Ownable {
    using SafeERC20 for IERC20;

    struct DynamicParams {
        uint256 baseTargetRatioBps;       // Base target ratio (50% = 5000)
        uint256 volatilityThresholdBps;   // Volatility threshold for adjustments
        uint256 trendAdjustmentBps;       // Max adjustment based on trend
        uint256 rebalanceThresholdBps;    // Deviation threshold to trigger rebalance
        uint256 maxSlippageBps;           // Maximum allowed slippage
        uint256 lookbackPeriod;           // Period for price trend analysis (seconds)
        bool adaptToVolatility;           // Whether to adapt to volatility
    }

    struct PriceData {
        uint256 timestamp;
        uint256 price;
        uint256 reserve0;
        uint256 reserve1;
    }

    struct RebalanceStats {
        uint256 totalRebalances;
        uint256 successfulRebalances;
        uint256 failedRebalances;
        uint256 totalGasUsed;
        uint256 lastRebalanceTime;
        uint256 currentTargetRatio;
        uint256 averageVolatility;
    }

    uint256 public constant BASIS_POINTS_DIVISOR = 10000;
    uint256 public constant DEFAULT_BASE_RATIO = 5000; // 50%
    uint256 public constant DEFAULT_VOLATILITY_THRESHOLD = 200; // 2%
    uint256 public constant DEFAULT_TREND_ADJUSTMENT = 500; // 5% max adjustment
    uint256 public constant DEFAULT_REBALANCE_THRESHOLD = 150; // 1.5%
    uint256 public constant DEFAULT_SLIPPAGE = 50; // 0.5%
    uint256 public constant DEFAULT_LOOKBACK = 3600; // 1 hour
    uint256 public constant MAX_PRICE_HISTORY = 24; // Store last 24 data points

    // Vault => Dynamic parameters
    mapping(address => DynamicParams) public dynamicParams;
    
    // Vault => Price history for trend analysis
    mapping(address => PriceData[]) public priceHistory;
    
    // Vault => Rebalance statistics
    mapping(address => RebalanceStats) public rebalanceStats;
    
    // Whitelisted vaults
    mapping(address => bool) public whitelistedVaults;
    
    // Events
    event RebalanceExecuted(
        address indexed vault,
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        uint256 newTargetRatio
    );
    
    event RebalanceFailed(address indexed vault, string reason);
    event VaultConfigured(address indexed vault, DynamicParams params);
    event PriceDataUpdated(address indexed vault, uint256 price, uint256 volatility);
    event TargetRatioAdjusted(address indexed vault, uint256 oldRatio, uint256 newRatio);

    modifier onlyWhitelistedVault() {
        require(whitelistedVaults[msg.sender], "DynamicRebalanceStrategy: Not whitelisted");
        _;
    }

    constructor() Ownable(msg.sender) {}

    function getStrategyName() external pure override returns (string memory) {
        return "DynamicRebalanceStrategy";
    }

    /**
     * @notice Check if rebalance is needed
     * @param vaultAddress Address of the vault
     */
    function checkRebalance(address vaultAddress) external view override returns (bool) {
        if (!whitelistedVaults[vaultAddress]) return false;
        
        DynamicParams memory params = dynamicParams[vaultAddress];
        if (params.baseTargetRatioBps == 0) return false;
        
        IALMVault vault = IALMVault(vaultAddress);
        address lpToken = vault.lpToken();
        
        // Get current reserves
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        if (reserve0 == 0 || reserve1 == 0) return false;
        
        // Calculate current ratio
        uint256 currentRatioBps = (uint256(reserve0) * BASIS_POINTS_DIVISOR) / (uint256(reserve0) + uint256(reserve1));
        
        // Get dynamic target ratio
        uint256 targetRatio = _calculateDynamicTargetRatio(vaultAddress, params);
        
        // Check deviation
        uint256 deviation = currentRatioBps > targetRatio 
            ? currentRatioBps - targetRatio 
            : targetRatio - currentRatioBps;
            
        return deviation >= params.rebalanceThresholdBps;
    }

    /**
     * @notice Execute rebalance with dynamic target adjustment
     * @param vaultAddress Address of the vault
     */
    function executeRebalance(address vaultAddress) external override onlyWhitelistedVault {
        require(vaultAddress == msg.sender, "DynamicRebalanceStrategy: Invalid caller");
        
        RebalanceStats storage stats = rebalanceStats[vaultAddress];
        uint256 gasStart = gasleft();
        
        // Update price data before rebalancing
        _updatePriceData(vaultAddress);
        
        try this.executeRebalanceInternal(vaultAddress) {
            stats.successfulRebalances++;
            stats.lastRebalanceTime = block.timestamp;
        } catch Error(string memory reason) {
            stats.failedRebalances++;
            emit RebalanceFailed(vaultAddress, reason);
            return;
        } catch {
            stats.failedRebalances++;
            emit RebalanceFailed(vaultAddress, "Unknown error");
            return;
        }
        
        stats.totalRebalances++;
        stats.totalGasUsed += gasStart - gasleft();
    }

    /**
     * @notice Internal rebalance logic with dynamic adjustments
     */
    function executeRebalanceInternal(address vaultAddress) external {
        require(msg.sender == address(this), "DynamicRebalanceStrategy: Internal only");
        
        DynamicParams memory params = dynamicParams[vaultAddress];
        IALMVault vault = IALMVault(vaultAddress);
        
        // Check price stability
        if (address(vault.priceGuard()) != address(0)) {
            require(vault.priceGuard().isOperationAllowed(vault.lpToken()), "DynamicRebalanceStrategy: Price unstable");
        }
        
        // Calculate dynamic target ratio
        uint256 dynamicTargetRatio = _calculateDynamicTargetRatio(vaultAddress, params);
        
        // Update stats with current target
        rebalanceStats[vaultAddress].currentTargetRatio = dynamicTargetRatio;
        
        // Get current reserves and calculate swap
        (address tokenIn, address tokenOut, uint256 amountToSwap) = _calculateSwapParams(
            vault, 
            dynamicTargetRatio
        );
        
        if (amountToSwap == 0) return;
        
        // Check vault balance
        require(IERC20(tokenIn).balanceOf(vaultAddress) >= amountToSwap, "DynamicRebalanceStrategy: Insufficient balance");
        
        // Execute swap
        uint256 amountOut = _executeSwapViaAdapter(vault, vaultAddress, tokenIn, tokenOut, amountToSwap, params.maxSlippageBps);
        
        emit RebalanceExecuted(vaultAddress, tokenIn, tokenOut, amountToSwap, amountOut, dynamicTargetRatio);
    }

    /**
     * @notice Calculate dynamic target ratio based on market conditions
     */
    function _calculateDynamicTargetRatio(
        address vaultAddress,
        DynamicParams memory params
    ) internal view returns (uint256) {
        if (!params.adaptToVolatility) {
            return params.baseTargetRatioBps;
        }
        
        PriceData[] storage history = priceHistory[vaultAddress];
        if (history.length < 2) {
            return params.baseTargetRatioBps;
        }
        
        // Calculate price trend and volatility
        (int256 trend, uint256 volatility) = _analyzePriceTrend(vaultAddress, params.lookbackPeriod);
        
        // Adjust target ratio based on trend
        int256 adjustment = 0;
        
        if (volatility > params.volatilityThresholdBps) {
            // High volatility: move towards more stable token (token1)
            adjustment = -int256(params.trendAdjustmentBps / 2);
        } else if (trend > 0) {
            // Positive trend: favor token0
            adjustment = int256((uint256(trend) * params.trendAdjustmentBps) / BASIS_POINTS_DIVISOR);
        } else if (trend < 0) {
            // Negative trend: favor token1
            adjustment = (trend * int256(params.trendAdjustmentBps)) / int256(BASIS_POINTS_DIVISOR);
        }
        
        // Apply adjustment with bounds checking
        int256 newRatio = int256(params.baseTargetRatioBps) + adjustment;
        
        // Ensure ratio stays within reasonable bounds (20% - 80%)
        if (newRatio < 2000) newRatio = 2000;
        if (newRatio > 8000) newRatio = 8000;
        
        return uint256(newRatio);
    }

    /**
     * @notice Analyze price trend and calculate volatility
     */
    function _analyzePriceTrend(
        address vaultAddress,
        uint256 lookbackPeriod
    ) internal view returns (int256 trend, uint256 volatility) {
        PriceData[] storage history = priceHistory[vaultAddress];
        uint256 length = history.length;
        
        if (length < 2) return (0, 0);
        
        uint256 cutoffTime = block.timestamp - lookbackPeriod;
        uint256 validDataPoints = 0;
        uint256 priceSum = 0;
        uint256 oldestPrice = 0;
        uint256 newestPrice = history[length - 1].price;
        
        // Calculate average price and find oldest valid price
        for (uint256 i = length; i > 0; i--) {
            if (history[i - 1].timestamp >= cutoffTime) {
                priceSum += history[i - 1].price;
                validDataPoints++;
                oldestPrice = history[i - 1].price;
            } else {
                break;
            }
        }
        
        if (validDataPoints < 2) return (0, 0);
        
        uint256 avgPrice = priceSum / validDataPoints;
        
        // Calculate trend (percentage change)
        if (oldestPrice > 0) {
            trend = (int256(newestPrice) - int256(oldestPrice)) * int256(BASIS_POINTS_DIVISOR) / int256(oldestPrice);
        }
        
        // Calculate volatility (standard deviation approximation)
        uint256 varianceSum = 0;
        uint256 validPoints = 0;
        
        for (uint256 i = length; i > 0 && validPoints < validDataPoints; i--) {
            if (history[i - 1].timestamp >= cutoffTime) {
                uint256 price = history[i - 1].price;
                uint256 diff = price > avgPrice ? price - avgPrice : avgPrice - price;
                varianceSum += (diff * diff);
                validPoints++;
            }
        }
        
        if (validPoints > 1) {
            volatility = (varianceSum / validPoints) * BASIS_POINTS_DIVISOR / (avgPrice * avgPrice);
        }
    }

    /**
     * @notice Update price data for trend analysis
     */
    function _updatePriceData(address vaultAddress) internal {
        IALMVault vault = IALMVault(vaultAddress);
        address lpToken = vault.lpToken();
        
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        
        if (reserve0 == 0 || reserve1 == 0) return;
        
        // Calculate price (token0/token1 ratio)
        uint256 price = (uint256(reserve0) * 1e18) / uint256(reserve1);
        
        PriceData[] storage history = priceHistory[vaultAddress];
        
        // Add new price data
        history.push(PriceData({
            timestamp: block.timestamp,
            price: price,
            reserve0: uint256(reserve0),
            reserve1: uint256(reserve1)
        }));
        
        // Remove old data if we exceed max history
        if (history.length > MAX_PRICE_HISTORY) {
            for (uint256 i = 0; i < history.length - 1; i++) {
                history[i] = history[i + 1];
            }
            history.pop();
        }
        
        // Calculate current volatility for stats
        DynamicParams memory params = dynamicParams[vaultAddress];
        (, uint256 volatility) = _analyzePriceTrend(vaultAddress, params.lookbackPeriod);
        rebalanceStats[vaultAddress].averageVolatility = volatility;
        
        emit PriceDataUpdated(vaultAddress, price, volatility);
    }

    /**
     * @notice Calculate swap parameters for dynamic target
     */
    function _calculateSwapParams(
        IALMVault vault,
        uint256 targetRatioBps
    ) internal view returns (
        address tokenIn,
        address tokenOut,
        uint256 amountToSwap
    ) {
        address lpToken = vault.lpToken();
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        
        uint256 totalValue = uint256(reserve0) + uint256(reserve1);
        uint256 targetReserve0 = (totalValue * targetRatioBps) / BASIS_POINTS_DIVISOR;
        
        if (uint256(reserve0) > targetReserve0) {
            tokenIn = vault.token0();
            tokenOut = vault.token1();
            amountToSwap = uint256(reserve0) - targetReserve0;
        } else {
            uint256 targetReserve1 = totalValue - targetReserve0;
            if (uint256(reserve1) > targetReserve1) {
                tokenIn = vault.token1();
                tokenOut = vault.token0();
                amountToSwap = uint256(reserve1) - targetReserve1;
            }
        }
    }

    /**
     * @notice Execute swap via SwapAdapter
     */
    function _executeSwapViaAdapter(
        IALMVault vault,
        address vaultAddress,
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 maxSlippageBps
    ) internal returns (uint256) {
        SwapAdapter adapter = vault.swapAdapter();
        
        // Calculate minimum output
        uint256 expectedOut = adapter.getAmountOut(tokenIn, tokenOut, amountIn);
        uint256 minAmountOut = adapter.calculateMinimumAmount(expectedOut, maxSlippageBps);
        
        // Transfer tokens from vault to this contract
        IERC20(tokenIn).safeTransferFrom(vaultAddress, address(this), amountIn);
        IERC20(tokenIn).approve(address(adapter), amountIn);
        
        // Execute swap through adapter
        return adapter.swapExactTokensForTokens(
            tokenIn,
            tokenOut,
            amountIn,
            minAmountOut
        );
    }

    // Admin functions

    /**
     * @notice Configure vault with dynamic parameters
     */
    function configureVault(
        address vault,
        uint256 baseTargetRatioBps,
        uint256 volatilityThresholdBps,
        uint256 trendAdjustmentBps,
        uint256 rebalanceThresholdBps,
        uint256 maxSlippageBps,
        uint256 lookbackPeriod,
        bool adaptToVolatility
    ) external onlyOwner {
        require(vault != address(0), "DynamicRebalanceStrategy: Invalid vault");
        require(baseTargetRatioBps <= BASIS_POINTS_DIVISOR, "DynamicRebalanceStrategy: Invalid ratio");
        require(rebalanceThresholdBps > 0, "DynamicRebalanceStrategy: Invalid threshold");
        require(maxSlippageBps < 1000, "DynamicRebalanceStrategy: Slippage too high");
        require(lookbackPeriod >= 300, "DynamicRebalanceStrategy: Lookback too short"); // Min 5 minutes
        
        dynamicParams[vault] = DynamicParams({
            baseTargetRatioBps: baseTargetRatioBps,
            volatilityThresholdBps: volatilityThresholdBps,
            trendAdjustmentBps: trendAdjustmentBps,
            rebalanceThresholdBps: rebalanceThresholdBps,
            maxSlippageBps: maxSlippageBps,
            lookbackPeriod: lookbackPeriod,
            adaptToVolatility: adaptToVolatility
        });
        
        whitelistedVaults[vault] = true;
        
        emit VaultConfigured(vault, dynamicParams[vault]);
    }
    
    /**
     * @notice Configure vault with default dynamic parameters
     */
    function configureVaultDefault(address vault) external onlyOwner {
        require(vault != address(0), "DynamicRebalanceStrategy: Invalid vault");
        
        dynamicParams[vault] = DynamicParams({
            baseTargetRatioBps: DEFAULT_BASE_RATIO,
            volatilityThresholdBps: DEFAULT_VOLATILITY_THRESHOLD,
            trendAdjustmentBps: DEFAULT_TREND_ADJUSTMENT,
            rebalanceThresholdBps: DEFAULT_REBALANCE_THRESHOLD,
            maxSlippageBps: DEFAULT_SLIPPAGE,
            lookbackPeriod: DEFAULT_LOOKBACK,
            adaptToVolatility: true
        });
        
        whitelistedVaults[vault] = true;
        
        emit VaultConfigured(vault, dynamicParams[vault]);
    }
    
    /**
     * @notice Remove vault from whitelist
     */
    function removeVault(address vault) external onlyOwner {
        whitelistedVaults[vault] = false;
        delete dynamicParams[vault];
        delete priceHistory[vault];
    }
    
    /**
     * @notice Emergency token recovery
     */
    function recoverToken(address token, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(owner(), amount);
    }
    
    // View functions
    
    /**
     * @notice Get dynamic parameters for a vault
     */
    function getDynamicParams(address vault) external view returns (DynamicParams memory) {
        return dynamicParams[vault];
    }
    
    /**
     * @notice Get rebalance statistics for a vault
     */
    function getRebalanceStats(address vault) external view returns (RebalanceStats memory) {
        return rebalanceStats[vault];
    }
    
    /**
     * @notice Get current dynamic target ratio
     */
    function getCurrentTargetRatio(address vault) external view returns (uint256) {
        DynamicParams memory params = dynamicParams[vault];
        return _calculateDynamicTargetRatio(vault, params);
    }
    
    /**
     * @notice Get price history for a vault
     */
    function getPriceHistory(address vault) external view returns (PriceData[] memory) {
        return priceHistory[vault];
    }
    
    /**
     * @notice Get current trend and volatility
     */
    function getCurrentTrendAndVolatility(address vault) external view returns (int256 trend, uint256 volatility) {
        DynamicParams memory params = dynamicParams[vault];
        return _analyzePriceTrend(vault, params.lookbackPeriod);
    }
}
