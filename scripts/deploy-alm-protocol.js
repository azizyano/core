// SPDX-License-Identifier: MIT
const hre = require("hardhat");

async function main() {
  console.log("Starting deployment of ALM Protocol...");

  // Get deployer
  const [deployer] = await ethers.getSigners();
  console.log("Deploying contracts with the account:", deployer.address);

  // Deploy configuration
  const config = {
    token0: "0x...", // Replace with actual token address
    token1: "0x...", // Replace with actual token address
    dexRouter: "0x...", // Replace with Uniswap V2 Router address
    lpToken: "0x...", // Replace with LP token address
    timelockDelay: 2 * 24 * 60 * 60, // 2 days
    depositFeeBps: 30, // 0.3%
    withdrawFeeBps: 30, // 0.3%
    harvestFeeBps: 100, // 1%
    performanceFeeBps: 2000, // 20%
  };

  // 1. Deploy Auxiliary Modules
  console.log("\n1. Deploying auxiliary modules...");

  // Deploy SwapAdapter
  const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
  const swapAdapter = await SwapAdapter.deploy(config.dexRouter);
  await swapAdapter.deployed();
  console.log("SwapAdapter deployed to:", swapAdapter.address);

  // Deploy PairQuoter
  const PairQuoter = await ethers.getContractFactory("PairQuoter");
  const pairQuoter = await PairQuoter.deploy();
  await pairQuoter.deployed();
  console.log("PairQuoter deployed to:", pairQuoter.address);

  // Deploy FeeDistributor
  const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
  const feeDistributor = await FeeDistributor.deploy();
  await feeDistributor.deployed();
  console.log("FeeDistributor deployed to:", feeDistributor.address);

  // Deploy PriceGuard
  const PriceGuard = await ethers.getContractFactory("PriceGuard");
  const priceGuard = await PriceGuard.deploy();
  await priceGuard.deployed();
  console.log("PriceGuard deployed to:", priceGuard.address);

  // Deploy GovernanceTimelock
  const GovernanceTimelock = await ethers.getContractFactory("GovernanceTimelock");
  const timelock = await GovernanceTimelock.deploy(
    config.timelockDelay,
    [deployer.address], // proposers
    [deployer.address], // executors
    deployer.address // admin
  );
  await timelock.deployed();
  console.log("GovernanceTimelock deployed to:", timelock.address);

  // Deploy ProxyAdmin
  const ALMProxyAdmin = await ethers.getContractFactory("ALMProxyAdmin");
  const proxyAdmin = await ALMProxyAdmin.deploy();
  await proxyAdmin.deployed();
  console.log("ALMProxyAdmin deployed to:", proxyAdmin.address);

  // 2. Deploy ALMVault Implementation
  console.log("\n2. Deploying ALMVault implementation...");
  const ALMVault = await ethers.getContractFactory("ALMVault");
  const vaultImplementation = await ALMVault.deploy(
    config.token0,
    config.token1,
    config.dexRouter,
    config.lpToken
  );
  await vaultImplementation.deployed();
  console.log("ALMVault implementation deployed to:", vaultImplementation.address);

  // 3. Deploy ALMVault Proxy
  console.log("\n3. Deploying ALMVault proxy...");
  const TransparentUpgradeableProxy = await ethers.getContractFactory(
    "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol:TransparentUpgradeableProxy"
  );
  
  // Prepare initialization data
  const initData = vaultImplementation.interface.encodeFunctionData("initialize", [
    "0x0000000000000000000000000000000000000000", // Initial strategy (will be set later)
    swapAdapter.address,
    pairQuoter.address,
    feeDistributor.address,
    priceGuard.address
  ]);

  const vaultProxy = await TransparentUpgradeableProxy.deploy(
    vaultImplementation.address,
    proxyAdmin.address,
    initData
  );
  await vaultProxy.deployed();
  console.log("ALMVault proxy deployed to:", vaultProxy.address);

  // Get vault instance through proxy
  const vault = await ALMVault.attach(vaultProxy.address);

  // 4. Deploy FixedRatioStrategy
  console.log("\n4. Deploying FixedRatioStrategy...");
  const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
  const strategy = await FixedRatioStrategy.deploy();
  await strategy.deployed();
  console.log("FixedRatioStrategy deployed to:", strategy.address);

  // 5. Configure contracts
  console.log("\n5. Configuring contracts...");

  // Configure SwapAdapter
  console.log("Configuring SwapAdapter...");
  await swapAdapter.whitelistVault(vault.address);

  // Configure FeeDistributor
  console.log("Configuring FeeDistributor...");
  await feeDistributor.configureVault(
    vault.address,
    config.depositFeeBps,
    config.withdrawFeeBps,
    config.harvestFeeBps,
    config.performanceFeeBps
  );

  // Add fee recipients
  await feeDistributor.addRecipient(
    deployer.address, // Treasury
    7000, // 70%
    "Treasury"
  );
  await feeDistributor.addRecipient(
    deployer.address, // Dev fund (change to actual address)
    3000, // 30%
    "Development Fund"
  );

  // Configure PriceGuard
  console.log("Configuring PriceGuard...");
  await priceGuard.configureDefaultPair(config.lpToken);

  // Configure Strategy
  console.log("Configuring FixedRatioStrategy...");
  await strategy.configureVaultDefault(vault.address);

  // Set strategy in vault
  console.log("Setting strategy in vault...");
  await vault.setStrategy(strategy.address);

  // 6. Deploy VaultFactory (optional)
  console.log("\n6. Deploying VaultFactory...");
  const VaultFactory = await ethers.getContractFactory("VaultFactory");
  const vaultFactory = await VaultFactory.deploy();
  await vaultFactory.deployed();
  console.log("VaultFactory deployed to:", vaultFactory.address);

  // 7. Transfer ownership to timelock (optional for production)
  console.log("\n7. Setting up governance...");
  // Uncomment for production
  // await vault.transferOwnership(timelock.address);
  // await swapAdapter.transferOwnership(timelock.address);
  // await feeDistributor.transferOwnership(timelock.address);
  // await priceGuard.transferOwnership(timelock.address);
  // await strategy.transferOwnership(timelock.address);

  // Print deployment summary
  console.log("\n=== Deployment Summary ===");
  console.log("ALMVault Proxy:", vault.address);
  console.log("ALMVault Implementation:", vaultImplementation.address);
  console.log("FixedRatioStrategy:", strategy.address);
  console.log("SwapAdapter:", swapAdapter.address);
  console.log("PairQuoter:", pairQuoter.address);
  console.log("FeeDistributor:", feeDistributor.address);
  console.log("PriceGuard:", priceGuard.address);
  console.log("GovernanceTimelock:", timelock.address);
  console.log("ProxyAdmin:", proxyAdmin.address);
  console.log("VaultFactory:", vaultFactory.address);

  // Save deployment addresses
  const fs = require("fs");
  const deploymentInfo = {
    network: hre.network.name,
    timestamp: new Date().toISOString(),
    contracts: {
      ALMVaultProxy: vault.address,
      ALMVaultImplementation: vaultImplementation.address,
      FixedRatioStrategy: strategy.address,
      SwapAdapter: swapAdapter.address,
      PairQuoter: pairQuoter.address,
      FeeDistributor: feeDistributor.address,
      PriceGuard: priceGuard.address,
      GovernanceTimelock: timelock.address,
      ProxyAdmin: proxyAdmin.address,
      VaultFactory: vaultFactory.address,
    },
    config: config,
  };

  fs.writeFileSync(
    `deployments/${hre.network.name}-deployment.json`,
    JSON.stringify(deploymentInfo, null, 2)
  );

  console.log("\nDeployment completed successfully!");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });