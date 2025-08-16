// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "./IStrategy.sol";
import "./PausableGuard.sol";
import "./SwapAdapter.sol";
import "./PairQuoter.sol";
import "./FeeDistributor.sol";
import "./PriceGuard.sol";
import "./interfaces/IUniswapV2.sol";

/**
 * @title ALMVaultDirect
 * @notice Non-upgradeable version of ALMVault for testing
 * @dev Direct deployment without proxy pattern
 */
contract ALMVaultDirect is PausableVault, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    // ============================================
    // STRUCTS
    // ============================================

    struct UserPosition {
        uint256 shares;
        uint256 initialDepositUSD;
        uint256 lastDepositTime;
        uint256 depositsCount;
    }

    struct VaultStats {
        uint256 totalDeposits;
        uint256 totalWithdrawals;
        uint256 totalHarvests;
        uint256 totalFeesCollected;
        uint256 lastRebalanceTime;
        uint256 averageAPY;
    }

    // ============================================
    // STATE VARIABLES
    // ============================================

    address public immutable token0;
    address public immutable token1;
    IUniswapV2Router public immutable dexRouter;
    address public immutable lpToken;

    address public currentStrategy;
    uint256 public totalShares;

    mapping(address => UserPosition) public userPositions;

    SwapAdapter public swapAdapter;
    PairQuoter public pairQuoter;
    FeeDistributor public feeDistributor;
    PriceGuard public priceGuard;
    
    VaultStats public vaultStats;
    
    uint256 public minDepositAmount;
    uint256 public maxTotalDeposits;
    uint256 public emergencyWithdrawPenaltyBps;
    
    // ============================================
    // CONSTANTS
    // ============================================
    
    uint256 public constant BASIS_POINTS = 10000;
    uint256 public constant MINIMUM_LIQUIDITY = 1000;
    
    // Keeper management
    address public keeper;
    bool public permissionlessRebalance;
    
    // ============================================
    // EVENTS
    // ============================================
    
    event Deposit(address indexed user, uint256 amount0, uint256 amount1, uint256 sharesMinted);
    event Withdraw(address indexed user, uint256 sharesBurned, uint256 amount0, uint256 amount1);
    event SingleSidedDeposit(address indexed user, address tokenIn, uint256 amountIn, uint256 sharesMinted);
    event RebalanceExecuted(address indexed strategy, uint256 timestamp, uint256 gasUsed);
    event StrategyUpdated(address indexed oldStrategy, address indexed newStrategy);
    event EmergencyWithdraw(address indexed user, uint256 shares, uint256 penalty);
    event ModulesUpdated(address swapAdapter, address pairQuoter, address feeDistributor, address priceGuard);
    event StrategyVote(address indexed user, address indexed preferredStrategy, uint256 votingPower);
    event KeeperUpdated(address indexed oldKeeper, address indexed newKeeper);
    event PermissionlessRebalanceToggled(bool enabled);

    // ============================================
    // MODIFIERS
    // ============================================

    modifier onlyStrategy() {
        require(msg.sender == currentStrategy, "ALMVault: Only strategy");
        _;
    }

    modifier onlyKeeper() {
        if (!permissionlessRebalance) {
            require(msg.sender == keeper, "ALMVault: Only keeper");
        }
        _;
    }

    // ============================================
    // CONSTRUCTOR
    // ============================================

    constructor(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _strategy,
        address _swapAdapter,
        address _pairQuoter,
        address _feeDistributor,
        address _priceGuard,
        address _keeper,
        address _owner
    ) Ownable(_owner) {
        require(_token0 != address(0), "ALMVault: Invalid token0");
        require(_token1 != address(0), "ALMVault: Invalid token1");
        require(_dexRouter != address(0), "ALMVault: Invalid router");
        require(_lpToken != address(0), "ALMVault: Invalid LP token");

        token0 = _token0;
        token1 = _token1;
        dexRouter = IUniswapV2Router(_dexRouter);
        lpToken = _lpToken;
        
        currentStrategy = _strategy;
        swapAdapter = SwapAdapter(_swapAdapter);
        pairQuoter = PairQuoter(_pairQuoter);
        feeDistributor = FeeDistributor(_feeDistributor);
        priceGuard = PriceGuard(_priceGuard);
        
        minDepositAmount = 0.01 ether;
        maxTotalDeposits = 1000000 ether;
        emergencyWithdrawPenaltyBps = 100; // 1%
        
        // Set keeper (can be zero address for permissionless)
        keeper = _keeper;
        permissionlessRebalance = (_keeper == address(0));
        
        // Grant admin roles to owner
        _grantRole(DEFAULT_ADMIN_ROLE, _owner);
        _grantRole(PAUSER_ROLE, _owner);
        _grantRole(EMERGENCY_ROLE, _owner);
    }

    // ============================================
    // USER FUNCTIONS
    // ============================================

    function deposit(
        uint256 amount0, 
        uint256 amount1
    ) external nonReentrant whenDepositsNotPaused returns (uint256 sharesMinted) {
        require(amount0 > 0 || amount1 > 0, "ALMVault: Zero amounts");
        
        (bool priceValid,) = priceGuard.checkPrice(lpToken);
        require(priceValid, "ALMVault: Price check failed");
        
        (uint256 optimalAmount0, uint256 optimalAmount1) = pairQuoter.getOptimalAmounts(
            lpToken,
            amount0,
            amount1
        );
        
        if (optimalAmount0 > 0) {
            IERC20(token0).safeTransferFrom(msg.sender, address(this), optimalAmount0);
        }
        if (optimalAmount1 > 0) {
            IERC20(token1).safeTransferFrom(msg.sender, address(this), optimalAmount1);
        }
        
        // Calculate and collect fees using direct push pattern
        uint256 fee0 = feeDistributor.calculateDepositFee(token0, optimalAmount0);
        uint256 fee1 = feeDistributor.calculateDepositFee(token1, optimalAmount1);
        
        // Transfer fees directly to FeeDistributor
        if (fee0 > 0) {
            IERC20(token0).safeTransfer(address(feeDistributor), fee0);
            feeDistributor.notifyDepositFee(token0, fee0);
        }
        if (fee1 > 0) {
            IERC20(token1).safeTransfer(address(feeDistributor), fee1);
            feeDistributor.notifyDepositFee(token1, fee1);
        }
        
        uint256 netAmount0 = optimalAmount0 - fee0;
        uint256 netAmount1 = optimalAmount1 - fee1;
        
        sharesMinted = _addLiquidity(netAmount0, netAmount1);
        
        userPositions[msg.sender].shares += sharesMinted;
        userPositions[msg.sender].lastDepositTime = block.timestamp;
        userPositions[msg.sender].depositsCount++;
        totalShares += sharesMinted;
        
        vaultStats.totalDeposits += optimalAmount0 + optimalAmount1;
        
        emit Deposit(msg.sender, optimalAmount0, optimalAmount1, sharesMinted);
    }

    function depositSingleSided(
        address tokenIn,
        uint256 amountIn
    ) external nonReentrant whenDepositsNotPaused returns (uint256 sharesMinted) {
        require(tokenIn == token0 || tokenIn == token1, "ALMVault: Invalid token");
        require(amountIn > minDepositAmount, "ALMVault: Below minimum");
        
        (bool priceValid,) = priceGuard.checkPrice(lpToken);
        require(priceValid, "ALMVault: Price check failed");
        
        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        
        // Calculate and collect fee using direct push pattern
        uint256 fee = feeDistributor.calculateDepositFee(tokenIn, amountIn);
        
        // Transfer fee directly to FeeDistributor
        if (fee > 0) {
            IERC20(tokenIn).safeTransfer(address(feeDistributor), fee);
            feeDistributor.notifyDepositFee(tokenIn, fee);
        }
        
        uint256 netAmount = amountIn - fee;
        
        IERC20(tokenIn).approve(address(swapAdapter), netAmount);
        (uint256 amount0, uint256 amount1) = swapAdapter.singleSidedDeposit(
            tokenIn,
            token0,
            token1,
            netAmount
        );
        
        sharesMinted = _addLiquidity(amount0, amount1);
        
        userPositions[msg.sender].shares += sharesMinted;
        userPositions[msg.sender].lastDepositTime = block.timestamp;
        userPositions[msg.sender].depositsCount++;
        totalShares += sharesMinted;
        
        emit SingleSidedDeposit(msg.sender, tokenIn, amountIn, sharesMinted);
    }

    function withdraw(
        uint256 shares
    ) external nonReentrant whenWithdrawalsNotPaused returns (uint256 amount0, uint256 amount1) {
        require(shares > 0, "ALMVault: Zero shares");
        require(userPositions[msg.sender].shares >= shares, "ALMVault: Insufficient shares");
        
        uint256 lpBalance = IERC20(lpToken).balanceOf(address(this));
        uint256 lpTokensToBurn = (shares * lpBalance) / totalShares;
        
        IERC20(lpToken).approve(address(dexRouter), lpTokensToBurn);
        (amount0, amount1) = dexRouter.removeLiquidity(
            token0,
            token1,
            lpTokensToBurn,
            0,
            0,
            address(this),
            block.timestamp + 300
        );
        
        // Calculate and collect withdrawal fees using direct push pattern
        uint256 fee0 = feeDistributor.calculateWithdrawFee(token0, amount0);
        uint256 fee1 = feeDistributor.calculateWithdrawFee(token1, amount1);
        
        // Transfer fees directly to FeeDistributor
        if (fee0 > 0) {
            IERC20(token0).safeTransfer(address(feeDistributor), fee0);
            feeDistributor.notifyWithdrawFee(token0, fee0);
        }
        if (fee1 > 0) {
            IERC20(token1).safeTransfer(address(feeDistributor), fee1);
            feeDistributor.notifyWithdrawFee(token1, fee1);
        }
        
        uint256 netAmount0 = amount0 - fee0;
        uint256 netAmount1 = amount1 - fee1;
        
        if (netAmount0 > 0) {
            IERC20(token0).safeTransfer(msg.sender, netAmount0);
        }
        if (netAmount1 > 0) {
            IERC20(token1).safeTransfer(msg.sender, netAmount1);
        }
        
        userPositions[msg.sender].shares -= shares;
        totalShares -= shares;
        
        vaultStats.totalWithdrawals += amount0 + amount1;
        
        emit Withdraw(msg.sender, shares, netAmount0, netAmount1);
    }

    function emergencyWithdraw(uint256 shares) external nonReentrant {
        require(shares > 0, "ALMVault: Zero shares");
        require(userPositions[msg.sender].shares >= shares, "ALMVault: Insufficient shares");
        
        uint256 penaltyShares = (shares * emergencyWithdrawPenaltyBps) / BASIS_POINTS;
        uint256 netShares = shares - penaltyShares;
        
        uint256 lpBalance = IERC20(lpToken).balanceOf(address(this));
        uint256 lpTokensToBurn = (netShares * lpBalance) / totalShares;
        
        IERC20(lpToken).approve(address(dexRouter), lpTokensToBurn);
        dexRouter.removeLiquidity(
            token0,
            token1,
            lpTokensToBurn,
            0,
            0,
            msg.sender,
            block.timestamp + 300
        );
        
        userPositions[msg.sender].shares -= shares;
        totalShares -= shares;
        
        emit EmergencyWithdraw(msg.sender, shares, penaltyShares);
    }

    // ============================================
    // KEEPER FUNCTIONS
    // ============================================

    function rebalance() external whenRebalanceNotPaused onlyKeeper {
        uint256 gasStart = gasleft();
        
        require(IStrategy(currentStrategy).checkRebalance(address(this)), "ALMVault: No rebalance needed");
        
        (bool priceValid,) = priceGuard.checkPrice(lpToken);
        require(priceValid, "ALMVault: Price unstable");
        
        IStrategy(currentStrategy).executeRebalance(address(this));
        
        vaultStats.totalHarvests++;
        vaultStats.lastRebalanceTime = block.timestamp;
        
        uint256 gasUsed = gasStart - gasleft();
        emit RebalanceExecuted(currentStrategy, block.timestamp, gasUsed);
    }

    // ============================================
    // ADMIN FUNCTIONS
    // ============================================

    function setStrategy(address _newStrategy) external onlyOwner {
        require(_newStrategy != address(0), "ALMVault: Invalid strategy");
        
        address oldStrategy = currentStrategy;
        currentStrategy = _newStrategy;
        
        emit StrategyUpdated(oldStrategy, _newStrategy);
    }

    /**
     * @notice Set the keeper address
     * @param _newKeeper New keeper address (zero address enables permissionless rebalancing)
     */
    function setKeeper(address _newKeeper) external onlyOwner {
        address oldKeeper = keeper;
        keeper = _newKeeper;
        permissionlessRebalance = (_newKeeper == address(0));
        
        emit KeeperUpdated(oldKeeper, _newKeeper);
        emit PermissionlessRebalanceToggled(permissionlessRebalance);
    }

    /**
     * @notice Toggle permissionless rebalancing
     * @param _enabled True to enable permissionless rebalancing
     */
    function setPermissionlessRebalance(bool _enabled) external onlyOwner {
        permissionlessRebalance = _enabled;
        if (_enabled) {
            keeper = address(0);
        }
        
        emit PermissionlessRebalanceToggled(_enabled);
    }

    /**
     * @notice Allow users to vote for strategy change (simplified governance)
     * @param _preferredStrategy Address of preferred strategy
     */
    function voteForStrategy(address _preferredStrategy) external {
        require(userPositions[msg.sender].shares > 0, "ALMVault: No voting power");
        require(_preferredStrategy != address(0), "ALMVault: Invalid strategy");
        
        // Simple voting mechanism - users can express preference
        // In a full implementation, this would include voting logic
        emit StrategyVote(msg.sender, _preferredStrategy, userPositions[msg.sender].shares);
    }

    function updateModules(
        address _swapAdapter,
        address _pairQuoter,
        address _feeDistributor,
        address _priceGuard
    ) external onlyOwner {
        if (_swapAdapter != address(0)) swapAdapter = SwapAdapter(_swapAdapter);
        if (_pairQuoter != address(0)) pairQuoter = PairQuoter(_pairQuoter);
        if (_feeDistributor != address(0)) feeDistributor = FeeDistributor(_feeDistributor);
        if (_priceGuard != address(0)) priceGuard = PriceGuard(_priceGuard);
        
        emit ModulesUpdated(_swapAdapter, _pairQuoter, _feeDistributor, _priceGuard);
    }

    function updateConfig(
        uint256 _minDepositAmount,
        uint256 _maxTotalDeposits,
        uint256 _emergencyWithdrawPenaltyBps
    ) external onlyOwner {
        require(_emergencyWithdrawPenaltyBps <= 1000, "ALMVault: Penalty too high");
        
        minDepositAmount = _minDepositAmount;
        maxTotalDeposits = _maxTotalDeposits;
        emergencyWithdrawPenaltyBps = _emergencyWithdrawPenaltyBps;
    }

    // ============================================
    // INTERNAL FUNCTIONS
    // ============================================

    function _addLiquidity(
        uint256 amount0,
        uint256 amount1
    ) private returns (uint256 sharesMinted) {
        IERC20(token0).approve(address(dexRouter), amount0);
        IERC20(token1).approve(address(dexRouter), amount1);
        
        uint256 lpBefore = IERC20(lpToken).balanceOf(address(this));
        
        dexRouter.addLiquidity(
            token0,
            token1,
            amount0,
            amount1,
            0,
            0,
            address(this),
            block.timestamp + 300
        );
        
        uint256 lpReceived = IERC20(lpToken).balanceOf(address(this)) - lpBefore;
        require(lpReceived > 0, "ALMVault: No LP received");
        
        if (totalShares == 0) {
            require(lpReceived > MINIMUM_LIQUIDITY, "ALMVault: Below minimum liquidity");
            sharesMinted = lpReceived - MINIMUM_LIQUIDITY;
            totalShares = MINIMUM_LIQUIDITY;
        } else {
            sharesMinted = (lpReceived * totalShares) / lpBefore;
        }
        
        return sharesMinted;
    }

    // ============================================
    // VIEW FUNCTIONS
    // ============================================

    function getVaultValue() public view returns (uint256 totalValue) {
        uint256 lpBalance = IERC20(lpToken).balanceOf(address(this));
        if (lpBalance == 0) return 0;
        
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(lpToken).getReserves();
        uint256 lpSupply = IUniswapV2Pair(lpToken).totalSupply();
        
        if (lpSupply == 0) return 0;
        
        uint256 vaultReserve0 = (uint256(reserve0) * lpBalance) / lpSupply;
        uint256 vaultReserve1 = (uint256(reserve1) * lpBalance) / lpSupply;
        
        totalValue = vaultReserve0 + vaultReserve1;
    }

    function getUserValue(address user) public view returns (uint256) {
        if (totalShares == 0) return 0;
        return (userPositions[user].shares * getVaultValue()) / totalShares;
    }

    function getSharePrice() public view returns (uint256) {
        if (totalShares == 0) return 1e18;
        return (getVaultValue() * 1e18) / totalShares;
    }

    function getUserPosition(address user) external view returns (
        uint256 shares,
        uint256 value,
        uint256 lastDepositTime,
        uint256 depositsCount
    ) {
        UserPosition memory position = userPositions[user];
        return (
            position.shares,
            getUserValue(user),
            position.lastDepositTime,
            position.depositsCount
        );
    }

    function canDeposit() external view returns (bool) {
        return !functionPaused[DEPOSIT_SELECTOR] && !globalPause;
    }

    function canWithdraw() external view returns (bool) {
        return !functionPaused[WITHDRAW_SELECTOR] && !globalPause;
    }

    /**
     * @notice Get keeper information
     * @return currentKeeper Current keeper address
     * @return isPermissionless Whether rebalancing is permissionless
     */
    function getKeeperInfo() external view returns (address currentKeeper, bool isPermissionless) {
        return (keeper, permissionlessRebalance);
    }
}
