// Minimal deployment script for testing core functionality
const hre = require("hardhat");
const { ethers } = require("hardhat");

// Hyperion testnet configuration
const HYPERION_CONFIG = {
  tokens: {
    USDC: { address: "0x2bb0cdded5f1fabc26660b7bddaee1faba786f19", decimals: 18, symbol: "USDC" },
    WMETIS: { address: "0x94765a5ad79ae18c6913449bf008a0b5f247d301", decimals: 18, symbol: "WMETIS" },
  },
  pair: {
    address: "0x0133d97c4917d589423e1b593c950b4ccea9f94c", // USDC-WMETIS LP
    token0: "USDC",
    token1: "WMETIS"
  },
  dexRouter: "0xa1cF48c109f8B5eEe38B406591FE27f11f685a1f"
};

async function main() {
  console.log("🚀 Minimal Core Deployment for Testing\n");

  // Get deployer
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with account:", deployer.address);
  console.log("Account balance:", ethers.formatEther(await ethers.provider.getBalance(deployer.address)), "ETH\n");

  const contracts = {};

  try {
    // 1. Deploy minimal auxiliary contracts
    console.log("📦 Phase 1: Deploying Essential Auxiliary Contracts\n");

    // Deploy SwapAdapter (needed for single-sided deposits)
    console.log("Deploying SwapAdapter...");
    const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
    contracts.swapAdapter = await SwapAdapter.deploy(HYPERION_CONFIG.dexRouter);
    await contracts.swapAdapter.waitForDeployment();
    console.log("✅ SwapAdapter deployed to:", await contracts.swapAdapter.getAddress());

    // Deploy PairQuoter (needed for optimal amounts)
    console.log("Deploying PairQuoter...");
    const PairQuoter = await ethers.getContractFactory("PairQuoter");
    contracts.pairQuoter = await PairQuoter.deploy();
    await contracts.pairQuoter.waitForDeployment();
    console.log("✅ PairQuoter deployed to:", await contracts.pairQuoter.getAddress());

    // Deploy minimal FeeDistributor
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

    // 2. Deploy Strategy
    console.log("\n📦 Phase 2: Deploying Strategy\n");

    console.log("Deploying FixedRatioStrategy...");
    const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
    contracts.strategy = await FixedRatioStrategy.deploy();
    await contracts.strategy.waitForDeployment();
    console.log("✅ FixedRatioStrategy deployed to:", await contracts.strategy.getAddress());

    // 3. Deploy ALMVault (direct version for testing)
    console.log("\n📦 Phase 3: Deploying ALMVault\n");

    console.log("Deploying ALMVaultDirect...");
    const ALMVault = await ethers.getContractFactory("ALMVaultDirect");
    
    contracts.vault = await ALMVault.deploy(
      HYPERION_CONFIG.tokens.USDC.address,
      HYPERION_CONFIG.tokens.WMETIS.address,
      HYPERION_CONFIG.dexRouter,
      HYPERION_CONFIG.pair.address,
      await contracts.strategy.getAddress(),
      await contracts.swapAdapter.getAddress(),
      await contracts.pairQuoter.getAddress(),
      await contracts.feeDistributor.getAddress(),
      await contracts.priceGuard.getAddress()
    );
    await contracts.vault.waitForDeployment();
    console.log("✅ ALMVault deployed to:", await contracts.vault.getAddress());

    // 4. Configure contracts
    console.log("\n⚙️  Phase 4: Basic Configuration\n");

    // Whitelist vault in SwapAdapter
    console.log("Whitelisting vault in SwapAdapter...");
    await contracts.swapAdapter.whitelistVault(await contracts.vault.getAddress());
    console.log("✅ Vault whitelisted");

    // Configure minimal fees (0% for testing)
    console.log("Configuring zero fees for testing...");
    await contracts.feeDistributor.configureVault(
      await contracts.vault.getAddress(),
      0, // 0% deposit fee
      0, // 0% withdraw fee
      0, // 0% harvest fee
      0  // 0% performance fee
    );
    console.log("✅ Zero fees configured");

    // Configure price guard with lenient settings
    console.log("Configuring PriceGuard...");
    await contracts.priceGuard.configurePair(
      HYPERION_CONFIG.pair.address,
      1000, // 10% max deviation (lenient for testing)
      60,   // 1 minute cooldown
      30,   // 30 seconds snapshot interval
      false // Disable circuit breaker for testing
    );
    console.log("✅ PriceGuard configured");

    // Configure strategy
    console.log("Configuring strategy...");
    await contracts.strategy.configureVault(
      await contracts.vault.getAddress(),
      5000, // 50% target ratio
      500,  // 5% rebalance threshold
      100,  // 1% max slippage
      0,    // No gas price limit
      true  // Use SwapAdapter
    );
    console.log("✅ Strategy configured");

    // 5. Print summary
    console.log("\n🎉 Deployment Complete!\n");
    console.log("=".repeat(60));
    console.log("Core Contracts:");
    console.log("  ALMVault:", await contracts.vault.getAddress());
    console.log("  Strategy:", await contracts.strategy.getAddress());
    console.log("\nSupporting Contracts:");
    console.log("  SwapAdapter:", await contracts.swapAdapter.getAddress());
    console.log("  PairQuoter:", await contracts.pairQuoter.getAddress());
    console.log("  FeeDistributor:", await contracts.feeDistributor.getAddress());
    console.log("  PriceGuard:", await contracts.priceGuard.getAddress());
    console.log("\nPair Configuration:");
    console.log("  USDC:", HYPERION_CONFIG.tokens.USDC.address);
    console.log("  WMETIS:", HYPERION_CONFIG.tokens.WMETIS.address);
    console.log("  LP Token:", HYPERION_CONFIG.pair.address);
    console.log("  DEX Router:", HYPERION_CONFIG.dexRouter);
    console.log("=".repeat(60));

    // Save deployment info
    const fs = require("fs");
    const path = require("path");
    const deploymentsDir = path.join(__dirname, "..", "deployments");
    
    if (!fs.existsSync(deploymentsDir)) {
      fs.mkdirSync(deploymentsDir);
    }

    const deploymentInfo = {
      network: "hyperion-testnet",
      timestamp: new Date().toISOString(),
      deployer: deployer.address,
      contracts: {
        vault: await contracts.vault.getAddress(),
        strategy: await contracts.strategy.getAddress(),
        swapAdapter: await contracts.swapAdapter.getAddress(),
        pairQuoter: await contracts.pairQuoter.getAddress(),
        feeDistributor: await contracts.feeDistributor.getAddress(),
        priceGuard: await contracts.priceGuard.getAddress()
      },
      pair: HYPERION_CONFIG.pair,
      tokens: HYPERION_CONFIG.tokens
    };

    fs.writeFileSync(
      path.join(deploymentsDir, "minimal-deployment-latest.json"),
      JSON.stringify(deploymentInfo, null, 2)
    );

    console.log("\n📋 Next Steps:");
    console.log("1. Get some test tokens (USDC and WMETIS)");
    console.log("2. Approve the vault to spend your tokens:");
    console.log(`   - USDC.approve(${await contracts.vault.getAddress()}, amount)`);
    console.log(`   - WMETIS.approve(${await contracts.vault.getAddress()}, amount)`);
    console.log("3. Test deposit:");
    console.log("   - vault.deposit(usdcAmount, wmetisAmount)");
    console.log("   - vault.depositSingleSided(tokenAddress, amount)");
    console.log("4. Check your position:");
    console.log("   - vault.getUserPosition(yourAddress)");

  } catch (error) {
    console.error("\n❌ Deployment failed:", error);
    throw error;
  }
}

// Run deployment
main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
