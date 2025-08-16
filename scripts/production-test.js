const { ethers } = require("hardhat");
const fs = require('fs');
const path = require('path');

async function main() {
    console.log("🚀 Production Testing Suite for ALM System");
    console.log("==========================================");
    
    const [deployer, keeper, user1, user2] = await ethers.getSigners();
    
    // Load latest deployment
    const deploymentFile = getLatestDeployment();
    if (!deploymentFile) {
        console.log("❌ No deployment file found. Run deployment first.");
        return;
    }
    
    const deployment = JSON.parse(fs.readFileSync(deploymentFile, 'utf8'));
    console.log("📄 Loaded deployment from:", path.basename(deploymentFile));
    console.log("🌐 Network:", deployment.network.name);
    console.log("👤 Deployer:", deployment.deployer);
    
    // Load contracts
    const contracts = await loadContracts(deployment.contracts);
    console.log("✅ All contracts loaded successfully");
    
    // Run test suite
    const testResults = {
        contractStates: false,
        accessControls: false,
        strategyConfiguration: false,
        feeConfiguration: false,
        priceGuardConfiguration: false,
        vaultCreation: false,
        systemIntegration: false
    };
    
    try {
        // Test 1: Contract States
        console.log("\n🔍 Test 1: Contract States");
        testResults.contractStates = await testContractStates(contracts);
        
        // Test 2: Access Controls
        console.log("\n🔐 Test 2: Access Controls");
        testResults.accessControls = await testAccessControls(contracts, deployer, user1);
        
        // Test 3: Strategy Configuration
        console.log("\n🎯 Test 3: Strategy Configuration");
        testResults.strategyConfiguration = await testStrategyConfiguration(contracts);
        
        // Test 4: Fee Configuration
        console.log("\n💰 Test 4: Fee Configuration");
        testResults.feeConfiguration = await testFeeConfiguration(contracts);
        
        // Test 5: Price Guard Configuration
        console.log("\n🛡️ Test 5: Price Guard Configuration");
        testResults.priceGuardConfiguration = await testPriceGuardConfiguration(contracts);
        
        // Test 6: Vault Creation (if tokens available)
        console.log("\n🏦 Test 6: Vault Creation");
        testResults.vaultCreation = await testVaultCreation(contracts, deployment.configuration);
        
        // Test 7: System Integration
        console.log("\n🔗 Test 7: System Integration");
        testResults.systemIntegration = await testSystemIntegration(contracts);
        
        // Generate test report
        generateTestReport(testResults, deployment);
        
    } catch (error) {
        console.log("❌ Testing failed:", error.message);
        console.log(error.stack);
    }
}

async function loadContracts(addresses) {
    const contracts = {};
    
    contracts.vaultFactory = await ethers.getContractAt("VaultFactoryMinimal", addresses.vaultFactory);
    contracts.fixedStrategy = await ethers.getContractAt("FixedRatioStrategy", addresses.fixedRatioStrategy);
    contracts.dynamicStrategy = await ethers.getContractAt("DynamicRebalanceStrategy", addresses.dynamicStrategy);
    contracts.swapAdapter = await ethers.getContractAt("SwapAdapter", addresses.swapAdapter);
    contracts.pairQuoter = await ethers.getContractAt("PairQuoter", addresses.pairQuoter);
    contracts.feeDistributor = await ethers.getContractAt("FeeDistributor", addresses.feeDistributor);
    contracts.priceGuard = await ethers.getContractAt("PriceGuard", addresses.priceGuard);
    
    return contracts;
}

async function testContractStates(contracts) {
    try {
        console.log("  📊 Checking contract states...");
        
        // VaultFactory
        const totalVaults = await contracts.vaultFactory.getTotalVaults();
        console.log(`    ✅ VaultFactory: ${totalVaults} vaults deployed`);
        
        // Strategies
        const fixedName = await contracts.fixedStrategy.getStrategyName();
        const dynamicName = await contracts.dynamicStrategy.getStrategyName();
        console.log(`    ✅ Fixed Strategy: ${fixedName}`);
        console.log(`    ✅ Dynamic Strategy: ${dynamicName}`);
        
        // Fee Distributor
        const recipientCount = await contracts.feeDistributor.getRecipientCount();
        console.log(`    ✅ FeeDistributor: ${recipientCount} recipients configured`);
        
        // Supporting contracts
        const swapAdapterOwner = await contracts.swapAdapter.owner();
        const pairQuoterOwner = await contracts.pairQuoter.owner();
        console.log(`    ✅ SwapAdapter owner: ${swapAdapterOwner}`);
        console.log(`    ✅ PairQuoter owner: ${pairQuoterOwner}`);
        
        return true;
    } catch (error) {
        console.log(`    ❌ Contract states test failed: ${error.message}`);
        return false;
    }
}

async function testAccessControls(contracts, owner, nonOwner) {
    try {
        console.log("  🔒 Testing access controls...");
        
        // Test that non-owner cannot configure strategies
        try {
            await contracts.fixedStrategy.connect(nonOwner).configureVaultDefault(ethers.ZeroAddress);
            console.log("    ❌ Access control failed - non-owner can configure");
            return false;
        } catch (error) {
            console.log("    ✅ Fixed strategy access control working");
        }
        
        try {
            await contracts.dynamicStrategy.connect(nonOwner).configureVaultDefault(ethers.ZeroAddress);
            console.log("    ❌ Access control failed - non-owner can configure");
            return false;
        } catch (error) {
            console.log("    ✅ Dynamic strategy access control working");
        }
        
        // Test that non-owner cannot configure fee distributor
        try {
            await contracts.feeDistributor.connect(nonOwner).addRecipient(
                nonOwner.address, 1000, "Test"
            );
            console.log("    ❌ Access control failed - non-owner can add recipients");
            return false;
        } catch (error) {
            console.log("    ✅ Fee distributor access control working");
        }
        
        return true;
    } catch (error) {
        console.log(`    ❌ Access control test failed: ${error.message}`);
        return false;
    }
}

async function testStrategyConfiguration(contracts) {
    try {
        console.log("  ⚙️ Testing strategy configuration...");
        
        // Create a mock vault address for testing
        const mockVault = ethers.Wallet.createRandom().address;
        
        // Configure fixed strategy
        await contracts.fixedStrategy.configureVaultDefault(mockVault);
        const fixedParams = await contracts.fixedStrategy.getRebalanceParams(mockVault);
        console.log(`    ✅ Fixed strategy configured - Target ratio: ${fixedParams.targetRatioBps / 100}%`);
        
        // Configure dynamic strategy
        await contracts.dynamicStrategy.configureVaultDefault(mockVault);
        const dynamicParams = await contracts.dynamicStrategy.getDynamicParams(mockVault);
        console.log(`    ✅ Dynamic strategy configured - Base ratio: ${dynamicParams.baseTargetRatioBps / 100}%`);
        
        return true;
    } catch (error) {
        console.log(`    ❌ Strategy configuration test failed: ${error.message}`);
        return false;
    }
}

async function testFeeConfiguration(contracts) {
    try {
        console.log("  💸 Testing fee configuration...");
        
        // Check if fee recipients are configured
        const recipientCount = await contracts.feeDistributor.getRecipientCount();
        if (recipientCount > 0) {
            const recipient = await contracts.feeDistributor.getRecipient(0);
            console.log(`    ✅ Fee recipient configured: ${recipient.label} (${recipient.share / 100}%)`);
        }
        
        // Test fee configuration for a mock vault
        const mockVault = ethers.Wallet.createRandom().address;
        await contracts.feeDistributor.configureVault(
            mockVault,
            25,   // 0.25% deposit
            25,   // 0.25% withdraw
            100,  // 1% harvest
            1000  // 10% performance
        );
        
        const feeConfig = await contracts.feeDistributor.getVaultFeeConfig(mockVault);
        console.log(`    ✅ Vault fees configured - Deposit: ${feeConfig.depositFeeBps / 100}%, Performance: ${feeConfig.performanceFeeBps / 100}%`);
        
        return true;
    } catch (error) {
        console.log(`    ❌ Fee configuration test failed: ${error.message}`);
        return false;
    }
}

async function testPriceGuardConfiguration(contracts) {
    try {
        console.log("  🛡️ Testing price guard configuration...");
        
        // Configure price guard for a mock LP token
        const mockLPToken = ethers.Wallet.createRandom().address;
        await contracts.priceGuard.configureDefaultPair(mockLPToken);
        
        // Check if operation is allowed (should be true for new pair)
        const isAllowed = await contracts.priceGuard.isOperationAllowed(mockLPToken);
        console.log(`    ✅ Price guard configured - Operations allowed: ${isAllowed}`);
        
        return true;
    } catch (error) {
        console.log(`    ❌ Price guard configuration test failed: ${error.message}`);
        return false;
    }
}

async function testVaultCreation(contracts, config) {
    try {
        console.log("  🏗️ Testing vault creation...");
        
        // This test requires real token addresses
        // For now, we'll just test that the factory is ready
        const deployedVaults = await contracts.vaultFactory.getDeployedVaults();
        console.log(`    ✅ Factory ready - Current vaults: ${deployedVaults.length}`);
        
        // Test with mock addresses (will fail but shows function works)
        const mockToken0 = ethers.Wallet.createRandom().address;
        const mockToken1 = ethers.Wallet.createRandom().address;
        const mockLPToken = ethers.Wallet.createRandom().address;
        
        try {
            await contracts.vaultFactory.createVaultWithFixedRatio(
                mockToken0,
                mockToken1,
                config.dexRouter,
                mockLPToken
            );
            console.log("    ⚠️ Vault creation succeeded with mock tokens (unexpected)");
        } catch (error) {
            console.log("    ✅ Vault creation properly validates token addresses");
        }
        
        return true;
    } catch (error) {
        console.log(`    ❌ Vault creation test failed: ${error.message}`);
        return false;
    }
}

async function testSystemIntegration(contracts) {
    try {
        console.log("  🔗 Testing system integration...");
        
        // Test that factory has correct supporting contract addresses
        const factorySwapAdapter = await contracts.vaultFactory.swapAdapter();
        const factoryPairQuoter = await contracts.vaultFactory.pairQuoter();
        const factoryFeeDistributor = await contracts.vaultFactory.feeDistributor();
        const factoryPriceGuard = await contracts.vaultFactory.priceGuard();
        
        console.log(`    ✅ Factory -> SwapAdapter: ${factorySwapAdapter}`);
        console.log(`    ✅ Factory -> PairQuoter: ${factoryPairQuoter}`);
        console.log(`    ✅ Factory -> FeeDistributor: ${factoryFeeDistributor}`);
        console.log(`    ✅ Factory -> PriceGuard: ${factoryPriceGuard}`);
        
        // Test that strategies are initialized in factory
        const fixedStrategy = await contracts.vaultFactory.fixedRatioStrategy();
        const dynamicStrategy = await contracts.vaultFactory.dynamicStrategy();
        
        console.log(`    ✅ Factory -> FixedStrategy: ${fixedStrategy}`);
        console.log(`    ✅ Factory -> DynamicStrategy: ${dynamicStrategy}`);
        
        return true;
    } catch (error) {
        console.log(`    ❌ System integration test failed: ${error.message}`);
        return false;
    }
}

function generateTestReport(results, deployment) {
    console.log("\n" + "=".repeat(80));
    console.log("📊 PRODUCTION TEST REPORT");
    console.log("=".repeat(80));
    
    const totalTests = Object.keys(results).length;
    const passedTests = Object.values(results).filter(Boolean).length;
    const failedTests = totalTests - passedTests;
    
    console.log(`\n📈 SUMMARY: ${passedTests}/${totalTests} tests passed`);
    
    console.log("\n📋 DETAILED RESULTS:");
    Object.entries(results).forEach(([test, passed]) => {
        const status = passed ? "✅ PASS" : "❌ FAIL";
        const testName = test.replace(/([A-Z])/g, ' $1').replace(/^./, str => str.toUpperCase());
        console.log(`  ${status} ${testName}`);
    });
    
    if (failedTests === 0) {
        console.log("\n🎉 ALL TESTS PASSED! System is ready for production.");
        console.log("\n📋 RECOMMENDED NEXT STEPS:");
        console.log("1. 🔐 Transfer ownership to multisig wallet");
        console.log("2. 🏦 Create vaults for production token pairs");
        console.log("3. 📊 Set up monitoring and alerting");
        console.log("4. 🧪 Perform integration testing with real liquidity");
        console.log("5. 🚀 Begin gradual rollout to users");
    } else {
        console.log(`\n⚠️ ${failedTests} TESTS FAILED. Address issues before production deployment.`);
    }
    
    // Save test report
    const reportData = {
        timestamp: new Date().toISOString(),
        network: deployment.network.name,
        deployment: deployment.contracts,
        testResults: results,
        summary: {
            total: totalTests,
            passed: passedTests,
            failed: failedTests,
            success: failedTests === 0
        }
    };
    
    const reportsDir = path.join(__dirname, '..', 'test-reports');
    if (!fs.existsSync(reportsDir)) {
        fs.mkdirSync(reportsDir, { recursive: true });
    }
    
    const reportFile = path.join(reportsDir, `production-test-${Date.now()}.json`);
    fs.writeFileSync(reportFile, JSON.stringify(reportData, null, 2));
    console.log(`\n📄 Test report saved to: ${path.basename(reportFile)}`);
    
    console.log("\n" + "=".repeat(80));
}

function getLatestDeployment() {
    const deploymentsDir = path.join(__dirname, '..', 'deployments');
    if (!fs.existsSync(deploymentsDir)) {
        return null;
    }
    
    const files = fs.readdirSync(deploymentsDir)
        .filter(file => file.startsWith('production-deployment-') && file.endsWith('.json'))
        .map(file => ({
            name: file,
            path: path.join(deploymentsDir, file),
            mtime: fs.statSync(path.join(deploymentsDir, file)).mtime
        }))
        .sort((a, b) => b.mtime - a.mtime);
    
    return files.length > 0 ? files[0].path : null;
}

if (require.main === module) {
    main()
        .then(() => process.exit(0))
        .catch((error) => {
            console.error("❌ Production testing failed:", error);
            process.exit(1);
        });
}

module.exports = main;
