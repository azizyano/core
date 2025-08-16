# Hyperhack AI Portfolio Tracker - Updated Core Contracts


✅ Deployment Complete!
============================================================
Core Contracts:
  VaultFactory: 0x7E446fe57a7609F1ED4b110281d330739639346A
  FixedRatioStrategy: 0x52f4097264584b9Ef366Cf738D1694522CD89B64
  DynamicRebalanceStrategy: 0x9f8Ca1E10D6AE35AAfd61415C14FEF4A81f2deAC

Supporting Contracts:
  SwapAdapter: 0x43fDa155DA601945CD4CBf39C62430779deE6Ae7
  PairQuoter: 0xf8084C29cd89452A4F42C253ef758F1C69981793
  FeeDistributor: 0xf5670A69Ee214B4540fF74e65AB663b09a911a47
  PriceGuard: 0x4a5d92e75d09b6877612Ef92ca55FCE87dee3d6f
============================================================

v 1 
┌─────────────────────────┬──────────────────────────────────────────────┐
│ Contract                │ Address                                      │
├─────────────────────────┼──────────────────────────────────────────────┤
│ VaultFactory            │ 0x1A9166d15F3463c0f3aB202d024a17780D7A05B2           │
│ FixedRatioStrategy      │ 0xd9A91398E4Ab2559332a483bD3C57F075e99F891     │
│ DynamicRebalanceStrategy│ 0x689599FEd9Ac273F1BF549577ED0FB6d29542D3B        │
│ SwapAdapter             │ 0x5D74Cae5205e45c5E478254e0BEE7d0b0eBB1fA9            │
│ PairQuoter              │ 0x5eba9283E469207B3233d353E60d16F42A907004             │
│ FeeDistributor          │ 0xc9D9085abe2fC634Dc14CA3A7f1350bEf10557aA         │
│ PriceGuard              │ 0x21ba64136b15631Ac17774c5575382412F909702             │
└─────────────────────────┴──────────────────────────────────────────────┘

## Overview

This is a simplified, production-grade Automated Liquidity Management (ALM) system for DeFi portfolio tracking and optimization. The system has been updated to remove governance complexity and focus on core functionality with user strategy selection.

## Key Updates Made

### ✅ Removed Unnecessary Contracts
- **GovernanceTimelock.sol** - Removed governance complexity
- **Keeper.sol** - Simplified keeper functionality into vault logic  
- **ProxyAdmin.sol** - Removed proxy complexity
- **ALMVault.sol** - Removed upgradeable version, using direct deployment

### ✅ Enhanced Multi-Vault Deployment
- **VaultFactory.sol** - Completely redesigned for easy multi-vault deployment
- Support for strategy selection during vault creation
- Vault management and monitoring capabilities
- Strategy switching functionality

### ✅ Two Strategy Options
- **FixedRatioStrategy.sol** - Maintains fixed token ratios (refined)
- **DynamicRebalanceStrategy.sol** - NEW: Adapts to market conditions and volatility
- User strategy selection and voting capabilities

### ✅ Simplified Core Vault
- **ALMVaultDirect.sol** - Main vault contract (non-upgradeable)
- User strategy voting functionality
- Simplified architecture without governance overhead

## Architecture

### Core Contracts

1. **VaultFactory.sol** - Factory for deploying multiple vault pools
   - Strategy selection during deployment
   - Multi-vault management
   - Strategy switching capabilities
   - Vault monitoring and statistics

2. **ALMVaultDirect.sol** - Main vault contract for user deposits and LP management
   - Multi-token deposit support
   - Single-sided deposit functionality
   - Emergency withdrawal with penalties
   - User strategy voting
   - Integrated fee collection

3. **FixedRatioStrategy.sol** - Strategy for maintaining fixed token ratios
   - Configurable target ratios (default 50/50)
   - Slippage protection
   - Rebalancing thresholds
   - Gas optimization

4. **DynamicRebalanceStrategy.sol** - NEW: Advanced strategy with market adaptation
   - Dynamic target ratio adjustment based on market conditions
   - Volatility monitoring and adaptation
   - Price trend analysis
   - Historical data tracking for decision making

### Supporting Contracts

5. **SwapAdapter.sol** - Handles token swaps and single-sided deposits
   - Whitelisted vault access
   - Slippage protection
   - Multi-path swap support

6. **PairQuoter.sol** - Calculates optimal deposit ratios and quotes
   - Real-time reserve reading
   - Impermanent loss calculations
   - Single-sided deposit calculations

7. **FeeDistributor.sol** - Manages protocol fee collection and distribution
   - Multiple fee types (deposit, withdraw, harvest, performance)
   - Configurable fee recipients
   - Batch distribution support

8. **PriceGuard.sol** - Price monitoring and circuit breaker
   - Deviation monitoring
   - Circuit breaker functionality
   - Historical price tracking

9. **PausableGuard.sol** - Emergency pause functionality
   - Granular function pausing
   - Role-based access control
   - Audit trail for pauses

## Setup

### Prerequisites
- Node.js v16+
- Hardhat
- OpenZeppelin Contracts v5.3.0

### Installation

```bash
cd core
npm install
```

### Configuration

1. Copy `.env.example` to `.env` and fill in:
   ```
   PRIVATE_KEY=your_private_key
   RPC_URL=your_rpc_url
   ETHERSCAN_API_KEY=your_api_key
   ```

2. Update deployment configuration in `scripts/deploy-updated.js`:
   - Token addresses
   - DEX router address
   - LP token address

### Compilation

```bash
npx hardhat compile
```

### Testing

```bash
npx hardhat test
```

### Deployment

```bash
npx hardhat run scripts/deploy-updated.js --network <network_name>
```

## Usage

### For Developers

1. **Deploy the system:**
   ```bash
   npx hardhat run scripts/deploy-updated.js --network <network>
   ```

2. **Create vaults with different strategies:**
   ```solidity
   // Fixed Ratio Strategy (50/50 balance)
   vaultFactory.createVaultWithFixedRatio(token0, token1, router, lpToken)
   
   // Dynamic Strategy (adapts to market conditions)
   vaultFactory.createVaultWithDynamicStrategy(token0, token1, router, lpToken)
   ```

3. **Manage multiple vaults:**
   ```solidity
   // Get all deployed vaults
   address[] memory vaults = vaultFactory.getDeployedVaults()
   
   // Get vaults by strategy
   address[] memory fixedRatioVaults = vaultFactory.getVaultsByStrategy(0)
   address[] memory dynamicVaults = vaultFactory.getVaultsByStrategy(1)
   ```

### For Users

1. **Deposit with both tokens:**
   ```solidity
   vault.deposit(amount0, amount1)
   ```

2. **Single-sided deposit:**
   ```solidity
   vault.depositSingleSided(tokenAddress, amount)
   ```

3. **Withdraw:**
   ```solidity
   vault.withdraw(shares)
   ```

4. **Vote for preferred strategy:**
   ```solidity
   vault.voteForStrategy(preferredStrategyAddress)
   ```

5. **Check position:**
   ```solidity
   (shares, value, lastDeposit, depositsCount) = vault.getUserPosition(userAddress)
   ```

### For Admins

1. **Add new strategies:**
   ```solidity
   vaultFactory.addStrategy(strategyAddress, "Strategy Name", "Description")
   ```

2. **Change vault strategy:**
   ```solidity
   vaultFactory.changeVaultStrategy(vaultAddress, newStrategyId)
   ```

3. **Monitor vault performance:**
   ```solidity
   VaultInfo memory info = vaultFactory.getVaultInfo(vaultAddress)
   ```

## Strategy Comparison

### Fixed Ratio Strategy
- **Best for:** Stable, predictable rebalancing
- **Target:** Maintains fixed token ratios (default 50/50)
- **Rebalancing:** Triggers when deviation exceeds threshold
- **Risk:** Lower complexity, predictable behavior

### Dynamic Rebalance Strategy  
- **Best for:** Adaptive market response
- **Target:** Adjusts ratios based on market conditions
- **Rebalancing:** Considers volatility, trends, and price history
- **Risk:** Higher complexity, potentially better returns

## Key Features

### Multi-Vault Support
- Deploy unlimited vault pools
- Each vault can use different strategies
- Easy vault management and monitoring
- Strategy switching capabilities

### User Strategy Selection
- Users can vote for preferred strategies
- Transparent strategy performance tracking
- Easy strategy comparison tools

### Simplified Architecture
- Removed governance complexity
- Direct deployment (no proxies)
- Streamlined codebase
- Focus on core functionality

### Enhanced Security
- Reentrancy protection on all state-changing functions
- Access control with role-based permissions
- Emergency pause functionality
- Price deviation monitoring with circuit breakers
- Slippage protection on all swaps

## Gas Optimizations

- Minimal storage operations
- Batch operations where possible
- Efficient struct packing
- View function gas optimization
- Strategy-specific optimizations

## Development Notes

### Removed Contracts
The following contracts were removed to simplify the system:
- `GovernanceTimelock.sol` - Complex governance not needed
- `Keeper.sol` - Functionality moved to vault logic
- `ProxyAdmin.sol` - Direct deployment preferred
- `ALMVault.sol` - Non-upgradeable version used instead

### New Features
- **VaultFactory**: Complete redesign for multi-vault deployment
- **DynamicRebalanceStrategy**: New adaptive strategy
- **User Voting**: Simple strategy preference mechanism
- **Enhanced Monitoring**: Better vault and strategy tracking

## License

MIT
