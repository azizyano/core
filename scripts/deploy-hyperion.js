// Hyperion Testnet deployment script with pair selection
const hre = require("hardhat");
const { ethers } = require("hardhat");
const fs = require("fs");
const path = require("path");

// Hyperion testnet token and pair configurations
const HYPERION_CONFIG = {
  tokens: {
    USDC: { address: "0x2bb0cdded5f1fabc26660b7bddaee1faba786f19", decimals: 18, symbol: "USDC" },
    USDT: { address: "0x3c099e287ec71b4aa61a7110287d715389329237", decimals: 6, symbol: "USDT" },
    WBTC: { address: "0x63d940f5b04235aba7e921a3b508ab1360d32706", decimals: 8, symbol: "WBTC" },
    WMETIS: { address: "0x94765a5ad79ae18c6913449bf008a0b5f247d301", decimals: 18, symbol: "WMETIS" },
  },
  pairs: {
    "USDC-WMETIS": {
      address: "0x0133d97c4917d589423e1b593c950b4ccea9f94c",
      token0: "USDC",
      token1: "WMETIS"
    },
    "USDT-WETH": {
      address: "0x37f8084c6ed4228378a7bec5819872b595b00223",
      token0: "USDT",
      token1: "WETH"
    },
    "USDT-WMETIS": {
      address: "0x9bced29d67aaf4dd06b77847e46d167f20f922ca",
      token0: "USDT",
      token1: "WMETIS"
    },
    "USDT-WBTC": {
      address: "0xab577f09a50fd8d50d2716684ad0ce20d2ef93ac",
      token0: "USDT",
      token1: "WBTC"
    },
    "USDT-DAI": {
      address: "0xb65aaae1d6209894aacbf937cb87b9296f5ba92a",
      token0: "USDT",
      token1: "DAI"
    },
    "WBTC-WETH": {
      address: "0x8904306832a972d102c4293e34f36334328ef990",
      token0: "WBTC",
      token1: "WETH"
    }
  },
  dexRouter: "0xa1cF48c109f8B5eEe38B406591FE27f11f685a1f", // TODO: Add the DEX Router address
  weth: "0x94765a5ad79ae18c6913449bf008a0b5f247d301" // TODO: Add WETH address if different from WMETIS
};

async function main() {
  console.log("🚀 Hyperion Testnet ALM Protocol Deployment\n");

  // Get deployer account
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with account:", deployer.address);
  console.log("Account balance:", (await ethers.provider.getBalance(deployer.address)).toString());

  // Get pair selection from command line or use default
  const selectedPair = process.env.PAIR || "USDC-WMETIS";
  console.log(`\nSelected pair: ${selectedPair}`);

  if (!HYPERION_CONFIG.pairs[selectedPair]) {
    console.error("Invalid pair selected. Available pairs:");
    Object.keys(HYPERION_CONFIG.pairs).forEach(pair => console.log(`  - ${pair}`));
    process.exit(1);
  }

  const pairConfig = HYPERION_CONFIG.pairs[selectedPair];
  const token0Config = HYPERION_CONFIG.tokens[pairConfig.token0];
  const token1Config = HYPERION_CONFIG.tokens[pairConfig.token1];

  if (!token0Config || !token1Config) {
    console.error("Token configuration not found for selected pair");
    process.exit(1);
  }

  console.log(`Token 0: ${token0Config.symbol} (${token0Config.address})`);
  console.log(`Token 1: ${token1Config.symbol} (${token1Config.address})`);
  console.log(`LP Token: ${pairConfig.address}`);

  // Check if router is configured
  if (!HYPERION_CONFIG.dexRouter || HYPERION_CONFIG.dexRouter === "0x...") {
    console.error("\n⚠️  DEX Router address not configured!");
    console.error("Please update HYPERION_CONFIG.dexRouter in this script or deploy.js");
    process.exit(1);
  }

  // Deployment parameters
  const deploymentParams = {
    timelockDelay: 60, // 1 minute for testnet
    depositFeeBps: 30, // 0.3%
    withdrawFeeBps: 30, // 0.3%
    harvestFeeBps: 100, // 1%
    performanceFeeBps: 2000, // 20%
    maxPriceDeviationBps: 500, // 5%
    priceCooldownPeriod: 300, // 5 minutes for testnet
    targetRatioBps: 5000, // 50%
    rebalanceThresholdBps: 100, // 1%
    maxSlippageBps: 50, // 0.5%
  };

  const contracts = {};

  try {
    // 1. Deploy Auxiliary Modules
    console.log("\n📦 Phase 1: Deploying Auxiliary Modules\n");

    // Deploy SwapAdapter
    console.log("Deploying SwapAdapter...");
    const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
    contracts.swapAdapter = await SwapAdapter.deploy(HYPERION_CONFIG.dexRouter);
    await contracts.swapAdapter.waitForDeployment();
    console.log("✅ SwapAdapter deployed to:", await contracts.swapAdapter.getAddress());

    // Deploy PairQuoter
    console.log("Deploying PairQuoter...");
    const PairQuoter = await ethers.getContractFactory("PairQuoter");
    contracts.pairQuoter = await PairQuoter.deploy();
    await contracts.pairQuoter.waitForDeployment();
    console.log("✅ PairQuoter deployed to:", await contracts.pairQuoter.getAddress());

    // Deploy FeeDistributor
    console.log("Deploying FeeDistributor...");
    const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
    contracts.feeDistributor = await FeeDistributor.deploy();
    await contracts.feeDistributor.waitForDeployment();
    console.log("✅ FeeDistributor deployed to:", await contracts.feeDistributor.getAddress());

    // Deploy PriceGuard
    console.log("Deploying PriceGuard...");
    const PriceGuard = await ethers.getContractFactory("PriceGuard");
    contracts.priceGuard = await PriceGuard.deploy();
    await contracts.priceGuard.waitForDeployment();
    console.log("✅ PriceGuard deployed to:", await contracts.priceGuard.getAddress());

    // Deploy GovernanceTimelock
    console.log("Deploying GovernanceTimelock...");
    const GovernanceTimelock = await ethers.getContractFactory("GovernanceTimelockTestnet");
    contracts.timelock = await GovernanceTimelock.deploy(
      deploymentParams.timelockDelay,
      [deployer.address],
      [deployer.address],
      deployer.address
    );
    await contracts.timelock.waitForDeployment();
    console.log("✅ GovernanceTimelock deployed to:", await contracts.timelock.getAddress());

    // Deploy ProxyAdmin
    console.log("Deploying ALMProxyAdmin...");
    const ALMProxyAdmin = await ethers.getContractFactory("ALMProxyAdmin");
    contracts.proxyAdmin = await ALMProxyAdmin.deploy();
    await contracts.proxyAdmin.waitForDeployment();
    console.log("✅ ALMProxyAdmin deployed to:", await contracts.proxyAdmin.getAddress());

    // 2. Deploy Core Contracts
    console.log("\n📦 Phase 2: Deploying Core Contracts\n");

    // Deploy ALMVault Implementation
    console.log("Deploying ALMVault implementation...");
    const ALMVault = await ethers.getContractFactory("ALMVault");
    contracts.vaultImplementation = await ALMVault.deploy(
      token0Config.address,
      token1Config.address,
      HYPERION_CONFIG.dexRouter,
      pairConfig.address
    );
    await contracts.vaultImplementation.waitForDeployment();
    console.log("✅ ALMVault implementation deployed to:", await contracts.vaultImplementation.getAddress());

    // Deploy FixedRatioStrategy
    console.log("Deploying FixedRatioStrategy...");
    const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
    contracts.strategy = await FixedRatioStrategy.deploy();
    await contracts.strategy.waitForDeployment();
    console.log("✅ FixedRatioStrategy deployed to:", await contracts.strategy.getAddress());

    // 3. Deploy Proxy and Initialize
    console.log("\n📦 Phase 3: Deploying Proxy and Initializing\n");

    // Prepare initialization data
    const initData = contracts.vaultImplementation.interface.encodeFunctionData("initialize", [
      await contracts.strategy.getAddress(),
      await contracts.swapAdapter.getAddress(),
      await contracts.pairQuoter.getAddress(),
      await contracts.feeDistributor.getAddress(),
      await contracts.priceGuard.getAddress()
    ]);

    // Deploy Transparent Proxy
    console.log("Deploying ALMVault proxy...");
    const TransparentUpgradeableProxy = await ethers.getContractFactory(
      "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol:TransparentUpgradeableProxy"
    );
    contracts.vaultProxy = await TransparentUpgradeableProxy.deploy(
      await contracts.vaultImplementation.getAddress(),
      await contracts.proxyAdmin.getAddress(),
      initData
    );
    await contracts.vaultProxy.waitForDeployment();
    const vaultProxyAddress = await contracts.vaultProxy.getAddress();
    console.log("✅ ALMVault proxy deployed to:", vaultProxyAddress);

    // Get vault instance through proxy
    contracts.vault = ALMVault.attach(vaultProxyAddress);

    // 4. Configure Contracts
    console.log("\n⚙️  Phase 4: Configuring Contracts\n");

    // Configure SwapAdapter
    console.log("Configuring SwapAdapter...");
    await contracts.swapAdapter.whitelistVault(vaultProxyAddress);
    await contracts.swapAdapter.setDefaultSlippage(deploymentParams.maxSlippageBps);
    console.log("✅ SwapAdapter configured");

    // Configure FeeDistributor
    console.log("Configuring FeeDistributor...");
    await contracts.feeDistributor.configureVault(
      vaultProxyAddress,
      deploymentParams.depositFeeBps,
      deploymentParams.withdrawFeeBps,
      deploymentParams.harvestFeeBps,
      deploymentParams.performanceFeeBps
    );

    // Add fee recipients
    await contracts.feeDistributor.addRecipient(
      deployer.address, // Treasury (change in production)
      7000, // 70%
      "Treasury"
    );
    await contracts.feeDistributor.addRecipient(
      deployer.address, // Dev fund (change in production)
      3000, // 30%
      "Development Fund"
    );
    console.log("✅ FeeDistributor configured");

    // Configure PriceGuard
    console.log("Configuring PriceGuard...");
    await contracts.priceGuard.configurePair(
      pairConfig.address,
      deploymentParams.maxPriceDeviationBps,
      deploymentParams.priceCooldownPeriod,
      60, // 1 minute snapshot interval for testnet
      true // Enable circuit breaker
    );
    console.log("✅ PriceGuard configured");

    // Configure Strategy
    console.log("Configuring FixedRatioStrategy...");
    await contracts.strategy.configureVault(
      vaultProxyAddress,
      deploymentParams.targetRatioBps,
      deploymentParams.rebalanceThresholdBps,
      deploymentParams.maxSlippageBps,
      0, // No gas price limit for testnet
      true // Use SwapAdapter
    );
    console.log("✅ FixedRatioStrategy configured");

    // Grant keeper role to deployer
    console.log("Setting up roles...");
    const KEEPER_ROLE = await contracts.vault.KEEPER_ROLE();
    await contracts.vault.grantRole(KEEPER_ROLE, deployer.address);
    console.log("✅ Roles configured");

    // 5. Save Deployment Information
    console.log("\n💾 Saving deployment information...\n");

    const deploymentInfo = {
      network: "Hyperion-testnet",
      pair: selectedPair,
      deployer: deployer.address,
      timestamp: new Date().toISOString(),
      contracts: {
        ALMVaultProxy: vaultProxyAddress,
        ALMVaultImplementation: await contracts.vaultImplementation.getAddress(),
        FixedRatioStrategy: await contracts.strategy.getAddress(),
        SwapAdapter: await contracts.swapAdapter.getAddress(),
        PairQuoter: await contracts.pairQuoter.getAddress(),
        FeeDistributor: await contracts.feeDistributor.getAddress(),
        PriceGuard: await contracts.priceGuard.getAddress(),
        GovernanceTimelock: await contracts.timelock.getAddress(),
        ProxyAdmin: await contracts.proxyAdmin.getAddress(),
      },
      configuration: {
        pair: {
          name: selectedPair,
          address: pairConfig.address,
          token0: {
            symbol: token0Config.symbol,
            address: token0Config.address,
            decimals: token0Config.decimals
          },
          token1: {
            symbol: token1Config.symbol,
            address: token1Config.address,
            decimals: token1Config.decimals
          }
        },
        infrastructure: {
          dexRouter: HYPERION_CONFIG.dexRouter,
          weth: HYPERION_CONFIG.weth,
        },
        parameters: deploymentParams,
      },
    };

    // Create deployments directory if it doesn't exist
    const deploymentsDir = path.join(__dirname, "..", "deployments");
    if (!fs.existsSync(deploymentsDir)) {
      fs.mkdirSync(deploymentsDir);
    }

    // Save deployment info
    const filename = `hyperion-testnet-${selectedPair}-${Date.now()}.json`;
    fs.writeFileSync(
      path.join(deploymentsDir, filename),
      JSON.stringify(deploymentInfo, null, 2)
    );

    // Also save as latest
    fs.writeFileSync(
      path.join(deploymentsDir, `hyperion-testnet-latest.json`),
      JSON.stringify(deploymentInfo, null, 2)
    );

    // 6. Print Summary
    console.log("\n🎉 Deployment Summary\n");
    console.log("=".repeat(60));
    console.log(`Network: Hyperion Testnet`);
    console.log(`Pair: ${selectedPair}`);
    console.log(`Token 0: ${token0Config.symbol} (${token0Config.address})`);
    console.log(`Token 1: ${token1Config.symbol} (${token1Config.address})`);
    console.log("=".repeat(60));
    console.log("Core Contracts:");
    console.log("  ALMVault Proxy:", vaultProxyAddress);
    console.log("  ALMVault Impl:", await contracts.vaultImplementation.getAddress());
    console.log("  Strategy:", await contracts.strategy.getAddress());
    console.log("\nAuxiliary Modules:");
    console.log("  SwapAdapter:", await contracts.swapAdapter.getAddress());
    console.log("  PairQuoter:", await contracts.pairQuoter.getAddress());
    console.log("  FeeDistributor:", await contracts.feeDistributor.getAddress());
    console.log("  PriceGuard:", await contracts.priceGuard.getAddress());
    console.log("  Timelock:", await contracts.timelock.getAddress());
    console.log("  ProxyAdmin:", await contracts.proxyAdmin.getAddress());
    console.log("=".repeat(60));

    console.log("\n✅ Deployment completed successfully!");
    console.log(`📄 Deployment info saved to: ${filename}`);

    // Instructions for next steps
    console.log("\n📋 Next Steps:");
    console.log("1. Test deposit functionality:");
    console.log(`   - Approve ${token0Config.symbol} and ${token1Config.symbol} for the vault`);
    console.log(`   - Call deposit() or depositSingleSided()`);
    console.log("\n2. Monitor vault:");
    console.log("   npm run manage:status");
    console.log("\n3. Check for rebalance:");
    console.log("   npm run manage:check-rebalance");

  } catch (error) {
    console.error("\n❌ Deployment failed:", error);
    throw error;
  }
}

// Usage instructions
if (require.main === module) {
  console.log("\n📖 Usage:");
  console.log("  Default (USDC-WMETIS): npx hardhat run scripts/deploy-hyperion.js --network immutable-testnet");
  console.log("  Specific pair: PAIR=USDT-WMETIS npx hardhat run scripts/deploy-hyperion.js --network immutable-testnet");
  console.log("\nAvailable pairs:");
  Object.keys(HYPERION_CONFIG.pairs).forEach(pair => {
    console.log(`  - ${pair}`);
  });
  console.log("");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
