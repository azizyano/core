# ALM (Automated Liquidity Management) System - Production Ready

## 🎯 Overview

This is a production-ready Automated Liquidity Management (ALM) system for DeFi protocols. The system provides automated rebalancing strategies for liquidity pools with comprehensive fee management, price monitoring, and safety features.

## 🏗️ Architecture

### Core Contracts

1. **VaultFactoryMinimal** - Size-optimized factory for deploying ALM vaults
2. **ALMVaultDirect** - Individual vault contract for managing liquidity positions
3. **FixedRatioStrategy** - Maintains fixed token ratios with configurable parameters
4. **DynamicRebalanceStrategy** - Adapts ratios based on market conditions and volatility

### Supporting Contracts

5. **SwapAdapter** - Handles token swaps and single-sided deposits
6. **PairQuoter** - Calculates optimal token ratios and quotes
7. **FeeDistributor** - Manages protocol fees collection and distribution
8. **PriceGuard** - Price monitoring and circuit breaker functionality
9. **PausableGuard** - Emergency pause functionality

### Interfaces

10. **IStrategy** - Standard interface for all rebalancing strategies

## 🚀 Deployment

### Prerequisites

```bash
npm install
npx hardhat compile
```

### Production Deployment

```bash
# Deploy all contracts with production configuration
npx hardhat run scripts/deploy-updated.js --network <your-network>

# Test the deployment
npx hardhat run scripts/production-test.js --network <your-network>
```

### Configuration

The deployment script includes production-ready configuration:

- **Fees**: 0.25% deposit/withdraw, 1% harvest, 10% performance
- **Strategy Parameters**: 50% target ratios, 1-2% rebalance thresholds
- **Price Guards**: 5% max deviation, 1-hour cooldown
- **Safety Features**: Circuit breakers, pause functionality

## 📋 Contract Details

### VaultFactoryMinimal

**Purpose**: Deploy and manage ALM vaults with minimal gas overhead

**Key Functions**:
- `createVaultWithFixedRatio()` - Create vault with fixed ratio strategy
- `createVaultWithDynamicStrategy()` - Create vault with dynamic strategy
- `initializeStrategies()` - Set up available strategies
- `getDeployedVaults()` - List all deployed vaults

### FixedRatioStrategy

**Purpose**: Maintain fixed token ratios (e.g., 50/50)

**Configuration**:
- Target ratio in basis points (5000 = 50%)
- Rebalance threshold (100 = 1% deviation)
- Maximum slippage tolerance
- Gas price limits

### DynamicRebalanceStrategy

**Purpose**: Adapt token ratios based on market conditions

**Features**:
- Volatility-based adjustments
- Price trend analysis
- Configurable lookback periods
- Automatic ratio optimization

### SwapAdapter

**Purpose**: Execute token swaps with slippage protection

**Features**:
- Single-sided deposit handling
- Slippage calculation and protection
- Whitelist-based access control
- Multiple DEX router support

### FeeDistributor

**Purpose**: Collect and distribute protocol fees

**Fee Types**:
- Deposit fees (0.25% default)
- Withdrawal fees (0.25% default)
- Harvest fees (1% default)
- Performance fees (10% default)

### PriceGuard

**Purpose**: Monitor prices and prevent operations during extreme volatility

**Features**:
- Circuit breaker functionality
- Price deviation monitoring
- Configurable cooldown periods
- Historical price tracking

## 🧪 Testing

### Basic Testing

```bash
# Run unit tests
npx hardhat test

# Run integration tests
npx hardhat run scripts/test-deployment.js --network localhost
```

### Production Testing

```bash
# Test deployed contracts
npx hardhat run scripts/production-test.js --network <your-network>
```

### Test Coverage

The testing suite covers:
- ✅ Contract deployment and initialization
- ✅ Access control mechanisms
- ✅ Strategy configuration and execution
- ✅ Fee collection and distribution
- ✅ Price monitoring and circuit breakers
- ✅ System integration and interoperability

## 🔧 Configuration Guide

### 1. Deploy System

```javascript
const deployment = await deployALMSystem({
    dexRouter: "0x...", // Your DEX router address
    fees: {
        deposit: 25,      // 0.25%
        withdraw: 25,     // 0.25%
        harvest: 100,     // 1%
        performance: 1000 // 10%
    }
});
```

### 2. Create Vaults

```javascript
const vaultAddress = await vaultFactory.createVaultWithFixedRatio(
    token0Address,
    token1Address,
    dexRouterAddress,
    lpTokenAddress
);
```

### 3. Configure Strategies

```javascript
// Fixed ratio strategy
await fixedRatioStrategy.configureVault(
    vaultAddress,
    5000, // 50% target ratio
    100,  // 1% rebalance threshold
    50,   // 0.5% max slippage
    0,    // No gas limit
    true  // Use swap adapter
);

// Dynamic strategy
await dynamicRebalanceStrategy.configureVault(
    vaultAddress,
    5000, // 50% base ratio
    200,  // 2% volatility threshold
    500,  // 5% trend adjustment
    150,  // 1.5% rebalance threshold
    50,   // 0.5% max slippage
    3600, // 1 hour lookback
    true  // Adapt to volatility
);
```

### 4. Configure Fees

```javascript
await feeDistributor.configureVault(
    vaultAddress,
    25,   // 0.25% deposit fee
    25,   // 0.25% withdraw fee
    100,  // 1% harvest fee
    1000  // 10% performance fee
);
```

### 5. Configure Price Guards

```javascript
await priceGuard.configurePair(
    lpTokenAddress,
    500,  // 5% max deviation
    3600, // 1 hour cooldown
    300,  // 5 minute snapshot interval
    true  // Enable circuit breaker
);
```

## 🛡️ Security Features

### Access Control
- Owner-only administrative functions
- Role-based permissions (KEEPER_ROLE, PAUSER_ROLE)
- Multi-signature wallet compatibility

### Safety Mechanisms
- Circuit breakers for extreme price movements
- Slippage protection on all swaps
- Emergency pause functionality
- Reentrancy guards

### Price Protection
- Real-time price monitoring
- Configurable deviation thresholds
- Automatic operation suspension
- Historical price tracking

## 📊 Monitoring

### Key Metrics to Monitor

1. **Vault Performance**
   - Total value locked (TVL)
   - Rebalance frequency
   - Fee collection rates
   - User deposit/withdrawal patterns

2. **Strategy Performance**
   - Rebalance success rate
   - Gas usage optimization
   - Price deviation triggers
   - Impermanent loss mitigation

3. **System Health**
   - Circuit breaker activations
   - Failed transactions
   - Price guard alerts
   - Emergency pause events

### Monitoring Commands

```javascript
// Check vault status
const vaultInfo = await vaultFactory.getVaultInfo(vaultAddress);

// Monitor strategy performance
const stats = await strategy.getRebalanceStats(vaultAddress);

// Check fee collection
const fees = await feeDistributor.totalFeesCollected(tokenAddress);

// Monitor price stability
const isAllowed = await priceGuard.isOperationAllowed(lpTokenAddress);
```

## 🚀 Production Checklist

### Pre-Deployment
- [ ] All contracts compiled without warnings
- [ ] Unit tests passing (100% coverage)
- [ ] Integration tests completed
- [ ] Security audit completed
- [ ] Gas optimization verified

### Deployment
- [ ] Deploy to testnet first
- [ ] Verify all contract addresses
- [ ] Test with small amounts
- [ ] Configure monitoring systems
- [ ] Set up alerting mechanisms

### Post-Deployment
- [ ] Transfer ownership to multisig
- [ ] Configure fee recipients
- [ ] Set up keeper bots for rebalancing
- [ ] Monitor system performance
- [ ] Prepare incident response procedures

## 📞 Support

### Documentation
- Contract interfaces in `/contracts/interfaces/`
- Deployment artifacts in `/deployments/`
- Test reports in `/test-reports/`

### Troubleshooting

**Common Issues**:
1. **Rebalance Failures**: Check price stability and slippage settings
2. **Fee Collection Issues**: Verify vault whitelisting in FeeDistributor
3. **Circuit Breaker Activation**: Monitor price deviation and adjust thresholds
4. **Access Denied**: Verify ownership and role assignments

### Emergency Procedures

**Circuit Breaker Activation**:
```javascript
await priceGuard.resetCircuitBreaker(lpTokenAddress);
```

**Emergency Pause**:
```javascript
await vault.pauseAllVaultOperations("Emergency maintenance");
```

**Fee Recovery**:
```javascript
await feeDistributor.distributeFees(tokenAddress);
```

## 📄 License

MIT License - See LICENSE file for details

## 🤝 Contributing

1. Fork the repository
2. Create feature branch
3. Add comprehensive tests
4. Submit pull request with detailed description

---

**⚠️ Important**: This system handles real financial assets. Always test thoroughly on testnets before mainnet deployment. Consider professional security audits for production use.
