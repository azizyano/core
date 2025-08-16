// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./interfaces/IUniswapV2.sol";

/**
 * @title SwapAdapter
 * @notice Handles single-sided deposits and token swaps for ALM vaults
 * @dev Provides a clean interface for vaults to perform swaps without bundling swap logic
 */
contract SwapAdapter is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    IUniswapV2Router public immutable router;
    uint256 public constant SLIPPAGE_PRECISION = 10000; // 100% = 10000
    uint256 public defaultSlippage = 50; // 0.5%
    
    // Whitelisted vaults that can use this adapter
    mapping(address => bool) public whitelistedVaults;
    
    event SwapExecuted(
        address indexed vault,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut
    );
    
    event VaultWhitelisted(address indexed vault);
    event VaultRemovedFromWhitelist(address indexed vault);
    event SlippageUpdated(uint256 newSlippage);
    
    modifier onlyWhitelistedVault() {
        require(whitelistedVaults[msg.sender], "SwapAdapter: Caller not whitelisted");
        _;
    }
    
    constructor(address _router) Ownable(msg.sender) {
        require(_router != address(0), "SwapAdapter: Invalid router");
        router = IUniswapV2Router(_router);
    }
    
    /**
     * @notice Swaps exact tokens for tokens
     * @param tokenA Token to swap from
     * @param tokenB Token to swap to
     * @param amountIn Amount of tokenA to swap
     * @param minAmountOut Minimum amount of tokenB to receive
     * @return amountOut Actual amount of tokenB received
     */
    function swapExactTokensForTokens(
        address tokenA,
        address tokenB,
        uint256 amountIn,
        uint256 minAmountOut
    ) external onlyWhitelistedVault nonReentrant returns (uint256 amountOut) {
        require(tokenA != tokenB, "SwapAdapter: Same token swap");
        require(amountIn > 0, "SwapAdapter: Zero amount");
        
        // Transfer tokens from vault to adapter
        IERC20(tokenA).safeTransferFrom(msg.sender, address(this), amountIn);
        
        // Approve router
        IERC20(tokenA).approve(address(router), amountIn);
        
        // Build path
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        
        // Execute swap
        uint256[] memory amounts = router.swapExactTokensForTokens(
            amountIn,
            minAmountOut,
            path,
            msg.sender, // Send directly to vault
            block.timestamp + 300
        );
        
        amountOut = amounts[1];
        
        emit SwapExecuted(msg.sender, tokenA, tokenB, amountIn, amountOut);
    }
    
    /**
     * @notice Swaps tokens for exact tokens
     * @param tokenA Token to swap from
     * @param tokenB Token to swap to
     * @param amountOut Exact amount of tokenB to receive
     * @param maxAmountIn Maximum amount of tokenA to spend
     * @return amountIn Actual amount of tokenA spent
     */
    function swapTokensForExactTokens(
        address tokenA,
        address tokenB,
        uint256 amountOut,
        uint256 maxAmountIn
    ) external onlyWhitelistedVault nonReentrant returns (uint256 amountIn) {
        require(tokenA != tokenB, "SwapAdapter: Same token swap");
        require(amountOut > 0, "SwapAdapter: Zero amount");
        
        // Transfer max tokens from vault to adapter
        IERC20(tokenA).safeTransferFrom(msg.sender, address(this), maxAmountIn);
        
        // Approve router
        IERC20(tokenA).approve(address(router), maxAmountIn);
        
        // Build path
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        
        // Execute swap
        uint256[] memory amounts = router.swapTokensForExactTokens(
            amountOut,
            maxAmountIn,
            path,
            msg.sender, // Send directly to vault
            block.timestamp + 300
        );
        
        amountIn = amounts[0];
        
        // Return excess tokens to vault
        uint256 excess = maxAmountIn - amountIn;
        if (excess > 0) {
            IERC20(tokenA).safeTransfer(msg.sender, excess);
        }
        
        emit SwapExecuted(msg.sender, tokenA, tokenB, amountIn, amountOut);
    }
    
    /**
     * @notice Handles single-sided deposit by swapping half to the other token
     * @param tokenIn Token being deposited
     * @param tokenA First token of the pair
     * @param tokenB Second token of the pair
     * @param amountIn Amount being deposited
     * @return amountA Amount of tokenA after swap
     * @return amountB Amount of tokenB after swap
     */
    function singleSidedDeposit(
        address tokenIn,
        address tokenA,
        address tokenB,
        uint256 amountIn
    ) external onlyWhitelistedVault nonReentrant returns (uint256 amountA, uint256 amountB) {
        require(tokenIn == tokenA || tokenIn == tokenB, "SwapAdapter: Invalid token");
        require(amountIn > 0, "SwapAdapter: Zero amount");
        
        // Transfer tokens from vault
        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        
        // Calculate swap amount (half of input)
        uint256 swapAmount = amountIn / 2;
        
        if (tokenIn == tokenA) {
            // Swap half of tokenA to tokenB
            IERC20(tokenA).approve(address(router), swapAmount);
            
            address[] memory path = new address[](2);
            path[0] = tokenA;
            path[1] = tokenB;
            
            // Get expected output with slippage
            uint256[] memory expectedAmounts = router.getAmountsOut(swapAmount, path);
            uint256 minAmountOut = calculateMinimumAmount(expectedAmounts[1], defaultSlippage);
            
            uint256[] memory amounts = router.swapExactTokensForTokens(
                swapAmount,
                minAmountOut,
                path,
                address(this),
                block.timestamp + 300
            );
            
            amountA = amountIn - swapAmount;
            amountB = amounts[1];
        } else {
            // Swap half of tokenB to tokenA
            IERC20(tokenB).approve(address(router), swapAmount);
            
            address[] memory path = new address[](2);
            path[0] = tokenB;
            path[1] = tokenA;
            
            // Get expected output with slippage
            uint256[] memory expectedAmounts = router.getAmountsOut(swapAmount, path);
            uint256 minAmountOut = calculateMinimumAmount(expectedAmounts[1], defaultSlippage);
            
            uint256[] memory amounts = router.swapExactTokensForTokens(
                swapAmount,
                minAmountOut,
                path,
                address(this),
                block.timestamp + 300
            );
            
            amountA = amounts[1];
            amountB = amountIn - swapAmount;
        }
        
        // Transfer both tokens back to vault
        IERC20(tokenA).safeTransfer(msg.sender, amountA);
        IERC20(tokenB).safeTransfer(msg.sender, amountB);
    }
    
    /**
     * @notice Get expected output amount for a swap
     * @param tokenA Token to swap from
     * @param tokenB Token to swap to
     * @param amountIn Amount to swap
     * @return amountOut Expected output amount
     */
    function getAmountOut(
        address tokenA,
        address tokenB,
        uint256 amountIn
    ) external view returns (uint256 amountOut) {
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        
        uint256[] memory amounts = router.getAmountsOut(amountIn, path);
        amountOut = amounts[1];
    }
    
    /**
     * @notice Get required input amount for desired output
     * @param tokenA Token to swap from
     * @param tokenB Token to swap to
     * @param amountOut Desired output amount
     * @return amountIn Required input amount
     */
    function getAmountIn(
        address tokenA,
        address tokenB,
        uint256 amountOut
    ) external view returns (uint256 amountIn) {
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        
        uint256[] memory amounts = router.getAmountsIn(amountOut, path);
        amountIn = amounts[0];
    }
    
    /**
     * @notice Calculate minimum output with slippage
     * @param expectedAmount Expected output amount
     * @param slippage Slippage in basis points (10000 = 100%)
     * @return minAmount Minimum acceptable amount
     */
    function calculateMinimumAmount(
        uint256 expectedAmount,
        uint256 slippage
    ) public pure returns (uint256 minAmount) {
        minAmount = expectedAmount * (SLIPPAGE_PRECISION - slippage) / SLIPPAGE_PRECISION;
    }
    
    // Admin functions
    
    function whitelistVault(address vault) external onlyOwner {
        require(vault != address(0), "SwapAdapter: Invalid vault");
        whitelistedVaults[vault] = true;
        emit VaultWhitelisted(vault);
    }
    
    function removeVaultFromWhitelist(address vault) external onlyOwner {
        whitelistedVaults[vault] = false;
        emit VaultRemovedFromWhitelist(vault);
    }
    
    function setDefaultSlippage(uint256 _slippage) external onlyOwner {
        require(_slippage <= 1000, "SwapAdapter: Slippage too high"); // Max 10%
        defaultSlippage = _slippage;
        emit SlippageUpdated(_slippage);
    }
    
    /**
     * @notice Emergency token recovery
     * @param token Token to recover
     * @param amount Amount to recover
     */
    function recoverToken(address token, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(owner(), amount);
    }
}
