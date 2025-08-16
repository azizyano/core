// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./interfaces/IUniswapV2.sol";

/**
 * @title PriceGuard
 * @notice On-chain price monitoring and circuit breaker for ALM vaults
 * @dev Monitors Uniswap pair prices and prevents operations during extreme volatility
 */
contract PriceGuard is Ownable {
    struct PriceSnapshot {
        uint256 price0Per1;
        uint256 price1Per0;
        uint256 timestamp;
        uint256 blockNumber;
    }
    
    struct PriceConfig {
        uint256 maxDeviationBps;      // Max price deviation in basis points
        uint256 cooldownPeriod;        // Time to wait after price shock
        uint256 minSnapshotInterval;   // Minimum time between snapshots
        bool circuitBreakerEnabled;    // Whether circuit breaker is active
    }
    
    uint256 public constant BASIS_POINTS = 10000;
    uint256 public constant PRECISION = 1e18;
    uint256 public constant DEFAULT_MAX_DEVIATION = 500; // 5%
    uint256 public constant DEFAULT_COOLDOWN = 3600; // 1 hour
    
    // Pair => Price configuration
    mapping(address => PriceConfig) public priceConfigs;
    
    // Pair => Latest price snapshot
    mapping(address => PriceSnapshot) public latestSnapshots;
    
    // Pair => Historical snapshots (circular buffer)
    mapping(address => PriceSnapshot[10]) public priceHistory;
    mapping(address => uint256) public historyIndex;
    
    // Pair => Circuit breaker state
    mapping(address => bool) public circuitBreakerActive;
    mapping(address => uint256) public circuitBreakerUntil;
    
    // Events
    event PriceSnapshotTaken(
        address indexed pair,
        uint256 price0Per1,
        uint256 price1Per0,
        uint256 timestamp
    );
    
    event CircuitBreakerTriggered(
        address indexed pair,
        uint256 priceDeviation,
        uint256 cooldownUntil
    );
    
    event CircuitBreakerReset(address indexed pair);
    event PriceConfigUpdated(address indexed pair, uint256 maxDeviation, uint256 cooldown);
    
    constructor() Ownable(msg.sender) {}
    
    /**
     * @notice Check if price is within acceptable range
     * @param pair Uniswap V2 pair address
     * @return isValid True if price is acceptable
     * @return deviation Current price deviation in basis points
     */
    function checkPrice(address pair) external returns (bool isValid, uint256 deviation) {
        require(priceConfigs[pair].maxDeviationBps > 0, "PriceGuard: Pair not configured");
        
        // Check if circuit breaker is active
        if (circuitBreakerActive[pair] && block.timestamp < circuitBreakerUntil[pair]) {
            return (false, 0);
        } else if (circuitBreakerActive[pair]) {
            // Reset circuit breaker if cooldown passed
            circuitBreakerActive[pair] = false;
            circuitBreakerUntil[pair] = 0;
            emit CircuitBreakerReset(pair);
        }
        
        // Take new snapshot if needed
        PriceSnapshot memory current = _takePriceSnapshot(pair);
        PriceSnapshot memory latest = latestSnapshots[pair];
        
        // First snapshot
        if (latest.timestamp == 0) {
            latestSnapshots[pair] = current;
            _addToHistory(pair, current);
            return (true, 0);
        }
        
        // Calculate deviation
        deviation = _calculateDeviation(latest.price0Per1, current.price0Per1);
        
        // Check if deviation exceeds threshold
        if (deviation > priceConfigs[pair].maxDeviationBps) {
            if (priceConfigs[pair].circuitBreakerEnabled) {
                _triggerCircuitBreaker(pair, deviation);
                return (false, deviation);
            }
        }
        
        // Update snapshot if enough time passed
        if (current.timestamp >= latest.timestamp + priceConfigs[pair].minSnapshotInterval) {
            latestSnapshots[pair] = current;
            _addToHistory(pair, current);
        }
        
        return (true, deviation);
    }
    
    /**
     * @notice Force update price snapshot
     * @param pair Uniswap V2 pair address
     */
    function updateSnapshot(address pair) external {
        require(priceConfigs[pair].maxDeviationBps > 0, "PriceGuard: Pair not configured");
        
        PriceSnapshot memory snapshot = _takePriceSnapshot(pair);
        latestSnapshots[pair] = snapshot;
        _addToHistory(pair, snapshot);
        
        emit PriceSnapshotTaken(pair, snapshot.price0Per1, snapshot.price1Per0, snapshot.timestamp);
    }
    
    /**
     * @notice Configure price monitoring for a pair
     * @param pair Uniswap V2 pair address
     * @param maxDeviationBps Maximum allowed price deviation
     * @param cooldownPeriod Circuit breaker cooldown time
     * @param minSnapshotInterval Minimum time between snapshots
     * @param enableCircuitBreaker Whether to enable circuit breaker
     */
    function configurePair(
        address pair,
        uint256 maxDeviationBps,
        uint256 cooldownPeriod,
        uint256 minSnapshotInterval,
        bool enableCircuitBreaker
    ) external onlyOwner {
        _configurePair(pair, maxDeviationBps, cooldownPeriod, minSnapshotInterval, enableCircuitBreaker);
    }

    /**
     * @notice Configure with default values
     * @param pair Uniswap V2 pair address
     */
    function configureDefaultPair(address pair) external onlyOwner {
        _configurePair(
            pair,
            DEFAULT_MAX_DEVIATION,
            DEFAULT_COOLDOWN,
            300, // 5 minutes
            true
        );
    }

    function _configurePair(
        address pair,
        uint256 maxDeviationBps,
        uint256 cooldownPeriod,
        uint256 minSnapshotInterval,
        bool enableCircuitBreaker
    ) internal {
        require(pair != address(0), "PriceGuard: Invalid pair");
        require(maxDeviationBps > 0 && maxDeviationBps < BASIS_POINTS, "PriceGuard: Invalid deviation");
        require(cooldownPeriod > 0, "PriceGuard: Invalid cooldown");

        priceConfigs[pair] = PriceConfig({
            maxDeviationBps: maxDeviationBps,
            cooldownPeriod: cooldownPeriod,
            minSnapshotInterval: minSnapshotInterval,
            circuitBreakerEnabled: enableCircuitBreaker
        });

        // Take initial snapshot
        if (latestSnapshots[pair].timestamp == 0) {
            PriceSnapshot memory snapshot = _takePriceSnapshot(pair);
            latestSnapshots[pair] = snapshot;
            _addToHistory(pair, snapshot);
        }

        emit PriceConfigUpdated(pair, maxDeviationBps, cooldownPeriod);
    }
    
    /**
     * @notice Reset circuit breaker manually
     * @param pair Uniswap V2 pair address
     */
    function resetCircuitBreaker(address pair) external onlyOwner {
        circuitBreakerActive[pair] = false;
        circuitBreakerUntil[pair] = 0;
        emit CircuitBreakerReset(pair);
    }
    
    /**
     * @notice Get price history for a pair
     * @param pair Uniswap V2 pair address
     * @return history Array of price snapshots
     */
    function getPriceHistory(address pair) external view returns (PriceSnapshot[10] memory) {
        return priceHistory[pair];
    }
    
    /**
     * @notice Calculate average price over history
     * @param pair Uniswap V2 pair address
     * @return avgPrice0Per1 Average price of token0 in terms of token1
     */
    function getAveragePrice(address pair) external view returns (uint256 avgPrice0Per1) {
        uint256 sum = 0;
        uint256 count = 0;
        
        for (uint256 i = 0; i < 10; i++) {
            if (priceHistory[pair][i].timestamp > 0) {
                sum += priceHistory[pair][i].price0Per1;
                count++;
            }
        }
        
        require(count > 0, "PriceGuard: No price history");
        avgPrice0Per1 = sum / count;
    }
    
    /**
     * @notice Check if operations are allowed for a pair
     * @param pair Uniswap V2 pair address
     * @return allowed True if operations can proceed
     */
    function isOperationAllowed(address pair) external view returns (bool) {
        if (!priceConfigs[pair].circuitBreakerEnabled) {
            return true;
        }
        
        return !circuitBreakerActive[pair] || block.timestamp >= circuitBreakerUntil[pair];
    }
    
    // Internal functions
    
    function _takePriceSnapshot(address pair) private view returns (PriceSnapshot memory) {
        (uint112 reserve0, uint112 reserve1,) = IUniswapV2Pair(pair).getReserves();
        require(reserve0 > 0 && reserve1 > 0, "PriceGuard: Empty reserves");
        
        return PriceSnapshot({
            price0Per1: (uint256(reserve1) * PRECISION) / uint256(reserve0),
            price1Per0: (uint256(reserve0) * PRECISION) / uint256(reserve1),
            timestamp: block.timestamp,
            blockNumber: block.number
        });
    }
    
    function _calculateDeviation(uint256 oldPrice, uint256 newPrice) private pure returns (uint256) {
        if (oldPrice == 0) return 0;
        
        uint256 diff;
        if (newPrice > oldPrice) {
            diff = newPrice - oldPrice;
        } else {
            diff = oldPrice - newPrice;
        }
        
        return (diff * BASIS_POINTS) / oldPrice;
    }
    
    function _triggerCircuitBreaker(address pair, uint256 deviation) private {
        circuitBreakerActive[pair] = true;
        circuitBreakerUntil[pair] = block.timestamp + priceConfigs[pair].cooldownPeriod;
        
        emit CircuitBreakerTriggered(pair, deviation, circuitBreakerUntil[pair]);
    }
    
    function _addToHistory(address pair, PriceSnapshot memory snapshot) private {
        uint256 index = historyIndex[pair];
        priceHistory[pair][index] = snapshot;
        historyIndex[pair] = (index + 1) % 10;
    }
}