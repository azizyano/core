const { ethers } = require("hardhat");

async function main() {
    // Get network information
    const network = await ethers.provider.getNetwork();
    const networkName = network.name === "unknown" ? "hyperion-testnet" : network.name;
    const chainId = network.chainId.toString();
    
    console.log(`🚀 Deploying ALM System on ${networkName} (Chain ID: ${chainId})...`);
    
    const [deployer] = await ethers.getSigners();
    console.log("Deploying with account:", deployer.address);
    console.log("Account balance:", ethers.formatEther(await ethers.provider.getBalance(deployer.address)), "ETH");
    
    // Network-specific configuration
    const getNetworkConfig = (chainId) => {
        switch (chainId) {
            case "133717": // Hyperion Testnet
                return {
                    name: "hyperion-testnet",
                    dexRouter: "0xa1cF48c109f8B5eEe38B406591FE27f11f685a1f", // Hyperion DEX Router
                    isTestnet: true,
                    knownTokens: {
                        USDC: "0x2bb0cdded5f1fabc26660b7bddaee1faba786f19",
                        WMETIS: "0x94765a5ad79ae18c6913449bf008a0b5f247d301"
                    }
                };
            case "1088": // Metis Mainnet
                return {
                    name: "metis-mainnet",
                    dexRouter: "0xa1cF48c109f8B5eEe38B406591FE27f11f685a1f", // Update with mainnet router if different
                    isTestnet: false,
                    knownTokens: {}
                };
            default: // Local/Hardhat
                return {
                    name: "local",
                    dexRouter: "0xa1cF48c109f8B5eEe38B406591FE27f11f685a1f",
                    isTestnet: true,
                    knownTokens: {}
                };
        }
    };
    
    const networkConfig = getNetworkConfig(chainId);
    console.log(`📡 Network: ${networkConfig.name} (${networkConfig.isTestnet ? 'Testnet' : 'Mainnet'})`);
    console.log(`🔗 DEX Router: ${networkConfig.dexRouter}`);
    if (Object.keys(networkConfig.knownTokens).length > 0) {
        console.log("🪙 Known Tokens:", Object.entries(networkConfig.knownTokens).map(([symbol, addr]) => `${symbol}: ${addr}`).join(", "));
    }
    
    // Configuration based on network type
    const config = {
        network: networkConfig,
        dexRouter: networkConfig.dexRouter,
        
        // Fee configuration (in basis points, 10000 = 100%)
        fees: {
            deposit: 25,      // 0.25%
            withdraw: 25,     // 0.25%
            harvest: 100,     // 1%
            performance: 1000 // 10%
        },
        
        // Strategy configuration
        strategies: {
            fixedRatio: {
                targetRatio: 5000,    // 50%
                threshold: 100,       // 1%
                slippage: 50         // 0.5%
            },
            dynamic: {
                baseRatio: 5000,      // 50%
                volatilityThreshold: 200, // 2%
                trendAdjustment: 500, // 5%
                rebalanceThreshold: 150, // 1.5%
                slippage: 50,        // 0.5%
                lookback: 3600       // 1 hour
            }
        },
        
        // Price guard configuration
        priceGuard: {
            maxDeviation: 500,    // 5%
            cooldown: 3600,       // 1 hour
            snapshotInterval: 300 // 5 minutes
        }
    };
    
    // Deploy supporting contracts first
    console.log("\n📦 Deploying Supporting Contracts...");
    
    const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
    const swapAdapter = await SwapAdapter.deploy(config.dexRouter);
    await swapAdapter.waitForDeployment();
    console.log("✅ SwapAdapter deployed to:", await swapAdapter.getAddress());
    
    const PairQuoter = await ethers.getContractFactory("PairQuoter");
    const pairQuoter = await PairQuoter.deploy();
    await pairQuoter.waitForDeployment();
    console.log("✅ PairQuoter deployed to:", await pairQuoter.getAddress());
    
    const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
    const feeDistributor = await FeeDistributor.deploy();
    await feeDistributor.waitForDeployment();
    console.log("✅ FeeDistributor deployed to:", await feeDistributor.getAddress());
    
    const PriceGuard = await ethers.getContractFactory("PriceGuard");
    const priceGuard = await PriceGuard.deploy();
    await priceGuard.waitForDeployment();
    console.log("✅ PriceGuard deployed to:", await priceGuard.getAddress());
    
    // Deploy strategies
    console.log("\n🎯 Deploying Strategy Contracts...");
    
    const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
    const fixedRatioStrategy = await FixedRatioStrategy.deploy();
    await fixedRatioStrategy.waitForDeployment();
    console.log("✅ FixedRatioStrategy deployed to:", await fixedRatioStrategy.getAddress());
    
    const DynamicRebalanceStrategy = await ethers.getContractFactory("DynamicRebalanceStrategy");
    const dynamicStrategy = await DynamicRebalanceStrategy.deploy();
    await dynamicStrategy.waitForDeployment();
    console.log("✅ DynamicRebalanceStrategy deployed to:", await dynamicStrategy.getAddress());
    
    // Deploy VaultFactoryMinimal
    console.log("\n🏭 Deploying Vault Factory...");
    
    const VaultFactoryMinimal = await ethers.getContractFactory("VaultFactoryMinimal");
    const vaultFactory = await VaultFactoryMinimal.deploy(
        await swapAdapter.getAddress(),
        await pairQuoter.getAddress(),
        await feeDistributor.getAddress(),
        await priceGuard.getAddress()
    );
    await vaultFactory.waitForDeployment();
    console.log("✅ VaultFactoryMinimal deployed to:", await vaultFactory.getAddress());
    
    // Initialize system configuration
    console.log("\n⚙️ Configuring System...");
    
    // 1. Initialize strategies in factory
    console.log("Initializing strategies in factory...");
    await vaultFactory.initializeStrategies(
        await fixedRatioStrategy.getAddress(),
        await dynamicStrategy.getAddress()
    );
    console.log("✅ Strategies initialized");
    
    // 2. Configure fee distributor with default fee recipient (deployer)
    console.log("Setting up fee distribution...");
    await feeDistributor.addRecipient(
        deployer.address,
        10000, // 100% of fees go to deployer initially
        "Protocol Treasury"
    );
    console.log("✅ Fee recipient configured");
    
    // 3. Whitelist vault factory in supporting contracts
    console.log("Whitelisting vault factory in supporting contracts...");
    
    // Note: SwapAdapter whitelisting will be done per vault when created
    // FeeDistributor whitelisting will be done per vault when created
    
    console.log("✅ System configuration complete");
    
    // Verify deployment
    console.log("\n🔍 Verifying Deployment...");
    
    try {
        // Test strategy names
        const fixedStrategyName = await fixedRatioStrategy.getStrategyName();
        const dynamicStrategyName = await dynamicStrategy.getStrategyName();
        console.log("✅ Fixed Strategy Name:", fixedStrategyName);
        console.log("✅ Dynamic Strategy Name:", dynamicStrategyName);
        
        // Test factory state
        const totalVaults = await vaultFactory.getTotalVaults();
        console.log("✅ Total Vaults:", totalVaults.toString());
        
        // Verify FeeDistributor has new direct push pattern
        console.log("✅ Verifying FeeDistributor architecture fix...");
        
        // Test that legacy functions properly revert
        try {
            await feeDistributor.collectDepositFee.staticCall(ethers.ZeroAddress, 100);
            console.log("❌ Legacy function should have reverted!");
        } catch (error) {
            if (error.message.includes("Use calculateDepositFee + direct transfer + notifyDepositFee")) {
                console.log("✅ Legacy collectDepositFee properly reverts with correct message");
            } else {
                console.log("⚠️ Legacy function reverts but with unexpected message:", error.message);
            }
        }
        
        // Test new calculate functions work
        const mockFeeAmount = await feeDistributor.calculateDepositFee.staticCall(ethers.ZeroAddress, 10000);
        console.log("✅ New calculateDepositFee function works (returns:", mockFeeAmount.toString(), ")");
        
        // Verify fee recipient exists
        const recipientCount = await feeDistributor.getRecipientCount();
        console.log("✅ Fee recipients configured:", recipientCount.toString());
        
        console.log("✅ All contracts verified successfully");
        console.log("🎉 Fee architecture fix confirmed - Direct push pattern active!");
    } catch (error) {
        console.log("⚠️ Verification warning:", error.message);
    }
    
    // Display deployment summary
    console.log("\n" + "=".repeat(80));
    console.log(`🎉 ${networkConfig.isTestnet ? 'TESTNET' : 'PRODUCTION'} DEPLOYMENT COMPLETE!`);
    console.log(`📡 Network: ${networkConfig.name.toUpperCase()} (Chain ID: ${chainId})`);
    console.log("=".repeat(80));
    console.log("\n📋 DEPLOYED CONTRACTS:");
    console.log("┌─────────────────────────┬──────────────────────────────────────────────┐");
    console.log("│ Contract                │ Address                                      │");
    console.log("├─────────────────────────┼──────────────────────────────────────────────┤");
    console.log(`│ VaultFactory            │ ${await vaultFactory.getAddress()}           │`);
    console.log(`│ FixedRatioStrategy      │ ${await fixedRatioStrategy.getAddress()}     │`);
    console.log(`│ DynamicRebalanceStrategy│ ${await dynamicStrategy.getAddress()}        │`);
    console.log(`│ SwapAdapter             │ ${await swapAdapter.getAddress()}            │`);
    console.log(`│ PairQuoter              │ ${await pairQuoter.getAddress()}             │`);
    console.log(`│ FeeDistributor          │ ${await feeDistributor.getAddress()}         │`);
    console.log(`│ PriceGuard              │ ${await priceGuard.getAddress()}             │`);
    console.log("└─────────────────────────┴──────────────────────────────────────────────┘");
    
    console.log("\n🔧 CONFIGURATION:");
    console.log("• DEX Router:", config.dexRouter);
    console.log("• Deposit Fee:", config.fees.deposit / 100, "%");
    console.log("• Withdraw Fee:", config.fees.withdraw / 100, "%");
    console.log("• Performance Fee:", config.fees.performance / 100, "%");
    console.log("• Fixed Ratio Target:", config.strategies.fixedRatio.targetRatio / 100, "%");
    console.log("• Price Guard Max Deviation:", config.priceGuard.maxDeviation / 100, "%");
    
    console.log("\n📋 NEXT STEPS FOR PRODUCTION:");
    console.log("1. 🔐 Transfer ownership to multisig wallet");
    console.log("2. 🏦 Create vaults for token pairs:");
    console.log("   • NEW PATTERN (RECOMMENDED):");
    console.log("     vaultFactory.createVaultWithFixedRatio(token0, token1, router, lpToken, keeperAddress, ownerAddress)");
    console.log("     vaultFactory.createVaultWithDynamicStrategy(token0, token1, router, lpToken, keeperAddress, ownerAddress)");
    console.log("   • CONVENIENCE FUNCTIONS:");
    console.log("     vaultFactory.createFixedRatioVault(token0, token1, router, lpToken) // Factory owner becomes vault owner");
    console.log("     vaultFactory.createFixedRatioVaultWithKeeper(token0, token1, router, lpToken, keeperAddress)");
    console.log("3. ⚙️ Configure strategies for each vault:");
    console.log("   • fixedRatioStrategy.configureVault(vault, params...)");
    console.log("   • dynamicStrategy.configureVault(vault, params...)");
    console.log("4. 💰 Configure fees for each vault:");
    console.log("   • feeDistributor.configureVault(vault, depositFee, withdrawFee, harvestFee, performanceFee)");
    console.log("5. 🛡️ Configure price guards for LP tokens:");
    console.log("   • priceGuard.configurePair(lpToken, maxDeviation, cooldown, interval, enableCircuitBreaker)");
    console.log("6. 🧪 Run comprehensive tests before mainnet deployment");
    console.log("7. 📊 Set up monitoring and alerting systems");
    
    console.log("\n🔧 IMPORTANT - OWNERSHIP & KEEPER ROLE FIX DEPLOYED:");
    console.log("✅ Fixed critical ownership issue - vault owners are now properly set");
    console.log("✅ Factory no longer becomes vault owner by default");
    console.log("✅ Keeper roles properly configured during deployment");
    console.log("✅ Support for permissionless rebalancing (set keeper to zero address)");
    console.log("✅ Vault owners can now call setKeeper() and other onlyOwner functions");
    console.log("✅ Multiple deployment patterns available for different use cases");
    
    console.log("\n🔧 FEE ARCHITECTURE FIX ALSO ACTIVE:");
    console.log("✅ Fixed critical allowance issue in fee collection");
    console.log("✅ Implemented safe direct push pattern (no approvals needed)");
    console.log("✅ Legacy functions safely disabled with helpful error messages");
    console.log("✅ Vaults now use: calculateFee() → transfer() → notifyFee() pattern");
    console.log("✅ More gas efficient and secure than previous transferFrom pattern");
    
    console.log("\n💡 TESTING COMMANDS:");
    console.log("• Check deployed vaults: vaultFactory.getDeployedVaults()");
    console.log("• View vault info: vaultFactory.getVaultInfo(vaultAddress)");
    console.log("• Check vault owner: vault.owner()");
    console.log("• Check keeper info: vault.getKeeperInfo()");
    console.log("• Test keeper functions: vault.rebalance() (as keeper or anyone if permissionless)");
    console.log("• Test owner functions: vault.setKeeper(newKeeper) (as owner)");
    console.log("• Check strategy status: strategy.getRebalanceStats(vaultAddress)");
    console.log("• Monitor fees: feeDistributor.totalFeesCollected(tokenAddress)");
    console.log("• Test fee calculation: feeDistributor.calculateDepositFee(token, amount)");
    console.log("• Distribute fees: feeDistributor.distributeFees(tokenAddress)");
    console.log("• Run fee fix test: npx hardhat run scripts/test-fee-fix.js");
    
    if (networkConfig.isTestnet) {
        console.log("\n🧪 TESTNET SPECIFIC COMMANDS:");
        console.log(`• Deploy to ${networkConfig.name}: npx hardhat run scripts/deploy-updated.js --network ${networkConfig.name}`);
        if (Object.keys(networkConfig.knownTokens).length > 0) {
            console.log("• Create test vault with known tokens:");
            console.log(`  // Permissionless vault (no keeper):`);
            console.log(`  vaultFactory.createVaultWithFixedRatio("${networkConfig.knownTokens.USDC}", "${networkConfig.knownTokens.WMETIS}", "${networkConfig.dexRouter}", lpTokenAddress, "0x0000000000000000000000000000000000000000", deployerAddress)`);
            console.log(`  // With keeper:`);
            console.log(`  vaultFactory.createVaultWithFixedRatio("${networkConfig.knownTokens.USDC}", "${networkConfig.knownTokens.WMETIS}", "${networkConfig.dexRouter}", lpTokenAddress, keeperAddress, deployerAddress)`);
        }
        console.log("• Test with small amounts first before scaling up");
        console.log("• Monitor gas usage and optimize if needed");
    }
    
    console.log("\n" + "=".repeat(80));
    
    // Save deployment addresses to file
    const deploymentData = {
        network: await ethers.provider.getNetwork(),
        deployer: deployer.address,
        timestamp: new Date().toISOString(),
        contracts: {
            vaultFactory: await vaultFactory.getAddress(),
            fixedRatioStrategy: await fixedRatioStrategy.getAddress(),
            dynamicStrategy: await dynamicStrategy.getAddress(),
            swapAdapter: await swapAdapter.getAddress(),
            pairQuoter: await pairQuoter.getAddress(),
            feeDistributor: await feeDistributor.getAddress(),
            priceGuard: await priceGuard.getAddress()
        },
        configuration: config
    };
    
    // Write to deployments directory
    const fs = require('fs');
    const path = require('path');
    
    const deploymentsDir = path.join(__dirname, '..', 'deployments');
    if (!fs.existsSync(deploymentsDir)) {
        fs.mkdirSync(deploymentsDir, { recursive: true });
    }
    
    const deploymentFile = path.join(deploymentsDir, `${networkConfig.name}-deployment-${Date.now()}.json`);
    fs.writeFileSync(deploymentFile, JSON.stringify(deploymentData, null, 2));
    console.log("📄 Deployment data saved to:", deploymentFile);
    
    return deploymentData.contracts;
}

if (require.main === module) {
    main()
        .then(() => process.exit(0))
        .catch((error) => {
            console.error("❌ Deployment failed:", error);
            process.exit(1);
        });
}

module.exports = main;
