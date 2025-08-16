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
 * @title FixedRatioStrategy
 * @notice Enhanced fixed ratio strategy with production features
 * @dev Maintains a target ratio between tokens using auxiliary modules
 */
contract FixedRatioStrategy is IStrategy, Ownable {
    using SafeERC20 for IERC20;

    struct RebalanceParams {
        uint256 targetRatioBps;        // Target ratio in basis points
        uint256 rebalanceThresholdBps; // Deviation threshold
        uint256 maxSlippageBps;        // Maximum allowed slippage
        uint256 maxGasPrice;           // Maximum gas price for rebalance
        bool useSwapAdapter;           // Whether to use SwapAdapter
    }

    struct RebalanceStats {
        uint256 totalRebalances;
        uint256 successfulRebalances;
        uint256 failedRebalances;
        uint256 totalGasUsed;
        uint256 lastRebalanceTime;
        uint256 lastRebalanceRatio;
    }

    uint256 public constant BASIS_POINTS_DIVISOR = 10000;
    uint256 public constant DEFAULT_TARGET_RATIO = 5000; // 50%
    uint256 public constant DEFAULT_THRESHOLD = 100; // 1%
    uint256 public constant DEFAULT_SLIPPAGE = 50; // 0.5%

    // Vault => Rebalance parameters
    mapping(address => RebalanceParams) public rebalanceParams;
    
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
        uint256 amountOut
    );
    
    event RebalanceFailed(address indexed vault, string reason);
    event VaultConfigured(address indexed vault, RebalanceParams params);
    event VaultWhitelisted(address indexed vault);
    event VaultRemovedFromWhitelist(address indexed vault);

    modifier onlyWhitelistedVault() {
        require(whitelistedVaults[msg.sender], "FixedRatioStrategy: Not whitelisted");
        _;
    }

    constructor() Ownable(msg.sender) {}

    function getStrategyName() external pure override returns (string memory) {
        return "FixedRatioStrategy";
    }

    /**
     * @notice Check if rebalance is needed
     * @param vaultAddress Address of the vault
     */
    function checkRebalance(address vaultAddress) external view override returns (bool) {
        if (!whitelistedVaults[vaultAddress]) return false;
        
        RebalanceParams memory params = rebalanceParams[vaultAddress];
        if (params.targetRatioBps == 0) return false;
        
        // Check gas price
        if (tx.gasprice > params.maxGasPrice && params.maxGasPrice > 0) {
            return false;
        }
        
        IALMVault vault = IALMVault(vaultAddress);
        address lpToken = vault.lpToken();
        
        // Get current reserves
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        if (reserve0 == 0 || reserve1 == 0) return false;
        
        // Calculate current ratio
        uint256 currentRatioBps = (uint256(reserve0) * BASIS_POINTS_DIVISOR) / (uint256(reserve0) + uint256(reserve1));
        
        // Check deviation
        uint256 deviation = currentRatioBps > params.targetRatioBps 
            ? currentRatioBps - params.targetRatioBps 
            : params.targetRatioBps - currentRatioBps;
            
        return deviation >= params.rebalanceThresholdBps;
    }

    /**
     * @notice Execute rebalance
     * @param vaultAddress Address of the vault
     */
    function executeRebalance(address vaultAddress) external override onlyWhitelistedVault {
        require(vaultAddress == msg.sender, "FixedRatioStrategy: Invalid caller");
        
        RebalanceStats storage stats = rebalanceStats[vaultAddress];
        
        uint256 gasStart = gasleft();
        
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
     * @notice Internal rebalance logic - separated for try/catch
     */
    function executeRebalanceInternal(address vaultAddress) external {
        require(msg.sender == address(this), "FixedRatioStrategy: Internal only");
        
        RebalanceParams memory params = rebalanceParams[vaultAddress];
        IALMVault vault = IALMVault(vaultAddress);
        
        // Check price stability
        if (address(vault.priceGuard()) != address(0)) {
            require(vault.priceGuard().isOperationAllowed(vault.lpToken()), "FixedRatioStrategy: Price unstable");
        }
        
        // Get current reserves and calculate swap
        (address tokenIn, address tokenOut, uint256 amountToSwap) = _calculateSwapParams(vault, params);
        
        if (amountToSwap == 0) return;
        
        // Check vault balance
        require(IERC20(tokenIn).balanceOf(vaultAddress) >= amountToSwap, "FixedRatioStrategy: Insufficient balance");
        
        // Execute swap
        if (params.useSwapAdapter && address(vault.swapAdapter()) != address(0)) {
            _executeSwapViaAdapter(vault, vaultAddress, tokenIn, tokenOut, amountToSwap, params.maxSlippageBps);
        } else {
            _executeDirectSwap(vault, vaultAddress, tokenIn, tokenOut, amountToSwap, params.maxSlippageBps);
        }
        
        // Update stats
        _updateRebalanceStats(vaultAddress, vault.lpToken());
    }
    
    /**
     * @notice Calculate swap parameters
     */
    function _calculateSwapParams(
        IALMVault vault,
        RebalanceParams memory params
    ) private view returns (
        address tokenIn,
        address tokenOut,
        uint256 amountToSwap
    ) {
        address lpToken = vault.lpToken();
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        
        uint256 totalValue = uint256(reserve0) + uint256(reserve1);
        uint256 targetReserve0 = (totalValue * params.targetRatioBps) / BASIS_POINTS_DIVISOR;
        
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
     * @notice Update rebalance statistics
     */
    function _updateRebalanceStats(address vaultAddress, address lpToken) private {
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        rebalanceStats[vaultAddress].lastRebalanceRatio = 
            (uint256(reserve0) * BASIS_POINTS_DIVISOR) / (uint256(reserve0) + uint256(reserve1));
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
    ) private {
        SwapAdapter adapter = vault.swapAdapter();
        
        // Calculate minimum output
        uint256 expectedOut = adapter.getAmountOut(tokenIn, tokenOut, amountIn);
        uint256 minAmountOut = adapter.calculateMinimumAmount(expectedOut, maxSlippageBps);
        
        // Transfer tokens from vault to this contract
        IERC20(tokenIn).safeTransferFrom(vaultAddress, address(this), amountIn);
        IERC20(tokenIn).approve(address(adapter), amountIn);
        
        // Execute swap through adapter (it will send tokens back to vault)
        uint256 amountOut = adapter.swapExactTokensForTokens(
            tokenIn,
            tokenOut,
            amountIn,
            minAmountOut
        );
        
        emit RebalanceExecuted(vaultAddress, tokenIn, tokenOut, amountIn, amountOut);
    }

    /**
     * @notice Execute direct swap via router
     */
    function _executeDirectSwap(
        IALMVault vault,
        address vaultAddress,
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 maxSlippageBps
    ) private {
        IUniswapV2Router router = vault.dexRouter();
        
        // Build path
        address[] memory path = new address[](2);
        path[0] = tokenIn;
        path[1] = tokenOut;
        
        // Calculate minimum output
        uint256[] memory amounts = router.getAmountsOut(amountIn, path);
        uint256 minAmountOut = (amounts[1] * (BASIS_POINTS_DIVISOR - maxSlippageBps)) / BASIS_POINTS_DIVISOR;
        
        // Transfer and approve
        IERC20(tokenIn).safeTransferFrom(vaultAddress, address(this), amountIn);
        IERC20(tokenIn).approve(address(router), amountIn);
        
        // Execute swap
        uint256[] memory swapAmounts = router.swapExactTokensForTokens(
            amountIn,
            minAmountOut,
            path,
            vaultAddress, // Send directly back to vault
            block.timestamp + 300
        );
        
        emit RebalanceExecuted(vaultAddress, tokenIn, tokenOut, amountIn, swapAmounts[1]);
    }

    // Admin functions

    /**
     * @notice Configure vault rebalance parameters
     */
    function configureVault(
        address vault,
        uint256 targetRatioBps,
        uint256 rebalanceThresholdBps,
        uint256 maxSlippageBps,
        uint256 maxGasPrice,
        bool useSwapAdapter
    ) public onlyOwner {
        require(vault != address(0), "FixedRatioStrategy: Invalid vault");
        require(targetRatioBps <= BASIS_POINTS_DIVISOR, "FixedRatioStrategy: Invalid ratio");
        require(rebalanceThresholdBps > 0, "FixedRatioStrategy: Invalid threshold");
        require(maxSlippageBps < 1000, "FixedRatioStrategy: Slippage too high");
        
        rebalanceParams[vault] = RebalanceParams({
            targetRatioBps: targetRatioBps,
            rebalanceThresholdBps: rebalanceThresholdBps,
            maxSlippageBps: maxSlippageBps,
            maxGasPrice: maxGasPrice,
            useSwapAdapter: useSwapAdapter
        });
        
        whitelistedVaults[vault] = true;
        
        emit VaultConfigured(vault, rebalanceParams[vault]);
        emit VaultWhitelisted(vault);
    }
    
    /**
     * @notice Configure vault with default parameters
     */
    function configureVaultDefault(address vault) external onlyOwner {
        configureVault(
            vault,
            DEFAULT_TARGET_RATIO,
            DEFAULT_THRESHOLD,
            DEFAULT_SLIPPAGE,
            0, // No gas limit
            true // Use SwapAdapter
        );
    }
    
    /**
     * @notice Remove vault from whitelist
     */
    function removeVault(address vault) external onlyOwner {
        whitelistedVaults[vault] = false;
        delete rebalanceParams[vault];
        emit VaultRemovedFromWhitelist(vault);
    }
    
    /**
     * @notice Update target ratio for a vault
     */
    function updateTargetRatio(address vault, uint256 newRatioBps) external onlyOwner {
        require(whitelistedVaults[vault], "FixedRatioStrategy: Vault not whitelisted");
        require(newRatioBps <= BASIS_POINTS_DIVISOR, "FixedRatioStrategy: Invalid ratio");
        
        rebalanceParams[vault].targetRatioBps = newRatioBps;
    }
    
    /**
     * @notice Update rebalance threshold
     */
    function updateThreshold(address vault, uint256 newThresholdBps) external onlyOwner {
        require(whitelistedVaults[vault], "FixedRatioStrategy: Vault not whitelisted");
        require(newThresholdBps > 0, "FixedRatioStrategy: Invalid threshold");
        
        rebalanceParams[vault].rebalanceThresholdBps = newThresholdBps;
    }
    
    /**
     * @notice Emergency token recovery
     */
    function recoverToken(address token, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(owner(), amount);
    }
    
    // View functions
    
    /**
     * @notice Get rebalance parameters for a vault
     */
    function getRebalanceParams(address vault) external view returns (RebalanceParams memory) {
        return rebalanceParams[vault];
    }
    
    /**
     * @notice Get rebalance statistics for a vault
     */
    function getRebalanceStats(address vault) external view returns (RebalanceStats memory) {
        return rebalanceStats[vault];
    }
    
    /**
     * @notice Calculate current ratio for a vault
     */
    function getCurrentRatio(address vault) external view returns (uint256 ratioBps) {
        IALMVault almVault = IALMVault(vault);
        address lpToken = almVault.lpToken();
        
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        if (reserve0 == 0 || reserve1 == 0) return 0;
        
        ratioBps = (uint256(reserve0) * BASIS_POINTS_DIVISOR) / (uint256(reserve0) + uint256(reserve1));
    }
    
    /**
     * @notice Calculate deviation from target
     */
    function getDeviation(address vault) external view returns (uint256 deviationBps) {
        RebalanceParams memory params = rebalanceParams[vault];
        if (params.targetRatioBps == 0) return 0;
        
        uint256 currentRatio = this.getCurrentRatio(vault);
        
        deviationBps = currentRatio > params.targetRatioBps 
            ? currentRatio - params.targetRatioBps 
            : params.targetRatioBps - currentRatio;
    }
    
    /**
     * @notice Estimate gas cost for rebalance
     */
    function estimateRebalanceGas(address vault) external view returns (uint256) {
        RebalanceStats memory stats = rebalanceStats[vault];
        if (stats.totalRebalances == 0) return 200000; // Default estimate
        
        return stats.totalGasUsed / stats.totalRebalances;
    }
}
