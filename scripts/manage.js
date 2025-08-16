// Helper script for post-deployment management
const hre = require("hardhat");
const fs = require("fs");
const path = require("path");

async function loadDeployment(network) {
  const deploymentPath = path.join(__dirname, "..", "deployments", `${network}-latest.json`);
  if (!fs.existsSync(deploymentPath)) {
    throw new Error(`No deployment found for network: ${network}`);
  }
  return JSON.parse(fs.readFileSync(deploymentPath, "utf8"));
}

async function main() {
  const [deployer] = await ethers.getSigners();
  const network = hre.network.name;
  
  console.log("Network:", network);
  console.log("Account:", deployer.address);

  // Load deployment
  const deployment = await loadDeployment(network);
  console.log("\nLoaded deployment from:", new Date(deployment.timestamp).toLocaleString());

  // Get contract instances
  const ALMVault = await ethers.getContractFactory("ALMVault");
  const vault = ALMVault.attach(deployment.contracts.ALMVaultProxy);

  const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
  const strategy = FixedRatioStrategy.attach(deployment.contracts.FixedRatioStrategy);

  const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
  const feeDistributor = FeeDistributor.attach(deployment.contracts.FeeDistributor);

  const PriceGuard = await ethers.getContractFactory("PriceGuard");
  const priceGuard = PriceGuard.attach(deployment.contracts.PriceGuard);

  // Example management functions
  const action = process.argv[2];

  switch (action) {
    case "status":
      console.log("\n📊 Vault Status:");
      console.log("Total Shares:", (await vault.totalShares()).toString());
      console.log("Current Strategy:", await vault.currentStrategy());
      
      const vaultStats = await vault.vaultStats();
      console.log("\nVault Statistics:");
      console.log("Total Deposits:", ethers.utils.formatEther(vaultStats.totalDeposits));
      console.log("Total Withdrawals:", ethers.utils.formatEther(vaultStats.totalWithdrawals));
      console.log("Total Harvests:", vaultStats.totalHarvests.toString());
      console.log("Last Rebalance:", new Date(vaultStats.lastRebalanceTime * 1000).toLocaleString());
      break;

    case "check-rebalance":
      console.log("\n🔄 Checking if rebalance is needed...");
      const needsRebalance = await strategy.checkRebalance(vault.address);
      console.log("Needs Rebalance:", needsRebalance);
      
      if (needsRebalance) {
        const currentRatio = await strategy.getCurrentRatio(vault.address);
        const deviation = await strategy.getDeviation(vault.address);
        console.log("Current Ratio:", currentRatio.toString(), "bps");
        console.log("Deviation:", deviation.toString(), "bps");
      }
      break;

    case "rebalance":
      console.log("\n🔄 Executing rebalance...");
      const tx = await vault.rebalance();
      console.log("Transaction hash:", tx.hash);
      await tx.wait();
      console.log("✅ Rebalance completed!");
      break;

    case "distribute-fees":
      console.log("\n💰 Distributing fees...");
      const token = process.argv[3];
      if (!token) {
        console.error("Please provide token address: npm run manage distribute-fees <token>");
        return;
      }
      
      const pendingFees = await feeDistributor.pendingDistribution(token);
      console.log("Pending fees:", ethers.utils.formatEther(pendingFees));
      
      if (pendingFees.gt(0)) {
        const tx = await feeDistributor.distributeFees(token);
        console.log("Transaction hash:", tx.hash);
        await tx.wait();
        console.log("✅ Fees distributed!");
      }
      break;

    case "price-status":
      console.log("\n📈 Price Guard Status:");
      const lpToken = deployment.configuration.tokens.lpToken;
      const priceConfig = await priceGuard.priceConfigs(lpToken);
      console.log("Max Deviation:", priceConfig.maxDeviationBps.toString(), "bps");
      console.log("Cooldown Period:", priceConfig.cooldownPeriod.toString(), "seconds");
      console.log("Circuit Breaker:", priceConfig.circuitBreakerEnabled);
      
      const latestSnapshot = await priceGuard.latestSnapshots(lpToken);
      console.log("\nLatest Price Snapshot:");
      console.log("Price 0/1:", ethers.utils.formatEther(latestSnapshot.price0Per1));
      console.log("Timestamp:", new Date(latestSnapshot.timestamp * 1000).toLocaleString());
      break;

    case "pause":
      console.log("\n⏸️  Pausing vault operations...");
      const reason = process.argv[3] || "Maintenance";
      await vault.pauseAllVaultOperations(reason);
      console.log("✅ Vault paused!");
      break;

    case "unpause":
      console.log("\n▶️  Unpausing vault operations...");
      await vault.unpauseAllVaultOperations();
      console.log("✅ Vault unpaused!");
      break;

    case "update-fee":
      const feeType = process.argv[3];
      const newFee = process.argv[4];
      if (!feeType || !newFee) {
        console.error("Usage: npm run manage update-fee <deposit|withdraw|harvest|performance> <feeBps>");
        return;
      }
      
      console.log(`\n💰 Updating ${feeType} fee to ${newFee} bps...`);
      const currentConfig = await feeDistributor.getVaultFeeConfig(vault.address);
      
      const newConfig = {
        depositFeeBps: feeType === "deposit" ? newFee : currentConfig.depositFeeBps,
        withdrawFeeBps: feeType === "withdraw" ? newFee : currentConfig.withdrawFeeBps,
        harvestFeeBps: feeType === "harvest" ? newFee : currentConfig.harvestFeeBps,
        performanceFeeBps: feeType === "performance" ? newFee : currentConfig.performanceFeeBps,
      };
      
      await feeDistributor.configureVault(
        vault.address,
        newConfig.depositFeeBps,
        newConfig.withdrawFeeBps,
        newConfig.harvestFeeBps,
        newConfig.performanceFeeBps
      );
      console.log("✅ Fee updated!");
      break;

    default:
      console.log("\n📋 Available commands:");
      console.log("  status                    - Show vault status and statistics");
      console.log("  check-rebalance          - Check if rebalance is needed");
      console.log("  rebalance                - Execute rebalance");
      console.log("  distribute-fees <token>  - Distribute collected fees");
      console.log("  price-status             - Show price guard status");
      console.log("  pause [reason]           - Pause vault operations");
      console.log("  unpause                  - Unpause vault operations");
      console.log("  update-fee <type> <bps>  - Update fee configuration");
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
