const { ethers, upgrades } = require("hardhat");

async function main() {
  const [deployer] = await ethers.getSigners();
  console.log("Deploying contracts with the account:", deployer.address);

  // Deploy configuration
  const config = {
    token0: "0x...", // Replace with actual token address
    token1: "0x...", // Replace with actual token address
    dexRouter: "0x...", // Replace with Uniswap V2 Router address
    lpToken: "0x...", // Replace with LP token address
  };

  // 1. Deploy PriceGuard
  console.log("\nDeploying PriceGuard...");
  const PriceGuard = await ethers.getContractFactory("PriceGuard");
  const priceGuard = await PriceGuard.deploy();
  await priceGuard.deployed();
  console.log("PriceGuard deployed to:", priceGuard.address);

  // 2. Deploy PairQuoter
  console.log("\nDeploying PairQuoter...");
  const PairQuoter = await ethers.getContractFactory("PairQuoter");
  const pairQuoter = await PairQuoter.deploy();
  await pairQuoter.deployed();
  console.log("PairQuoter deployed to:", pairQuoter.address);

  // 3. Deploy FeeDistributor
  console.log("\nDeploying FeeDistributor...");
  const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
  const feeDistributor = await FeeDistributor.deploy();
  await feeDistributor.deployed();
  console.log("FeeDistributor deployed to:", feeDistributor.address);

  // 4. Deploy SwapAdapter
  console.log("\nDeploying SwapAdapter...");
  const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
  const swapAdapter = await SwapAdapter.deploy(config.dexRouter);
  await swapAdapter.deployed();
  console.log("SwapAdapter deployed to:", swapAdapter.address);

  // 5. Deploy FixedRatioStrategy
  console.log("\nDeploying FixedRatioStrategy...");
  const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
  const strategy = await FixedRatioStrategy.deploy();
  await strategy.deployed();
  console.log("FixedRatioStrategy deployed to:", strategy.address);

  // 6. Deploy ALMVault (UUPS Proxy)
  console.log("\nDeploying ALMVault...");
  const ALMVault = await ethers.getContractFactory("ALMVault");
  const almVault = await upgrades.deployProxy(
    ALMVault,
    [
      strategy.address,
      swapAdapter.address,
      pairQuoter.address,
      feeDistributor.address,
      priceGuard.address
    ],
    {
      initializer: 'initialize',
      constructorArgs: [
        config.token0,
        config.token1,
        config.dexRouter,
        config.lpToken
      ],
      unsafeAllow: ['constructor']
    }
  );
  await almVault.deployed();
  console.log("ALMVault proxy deployed to:", almVault.address);

  // 7. Configure modules
  console.log("\nConfiguring modules...");
  
  // Whitelist vault in SwapAdapter
  await swapAdapter.whitelistVault(almVault.address);
  console.log("Vault whitelisted in SwapAdapter");

  // Configure vault in FeeDistributor
  await feeDistributor.configureVault(
    almVault.address,
    10, // 0.1% deposit fee
    10, // 0.1% withdraw fee
    20, // 0.2% harvest fee
    1000 // 10% performance fee
  );
  console.log("Vault configured in FeeDistributor");

  // Configure pair in PriceGuard
  await priceGuard.configureDefaultPair(config.lpToken);
  console.log("Pair configured in PriceGuard");

  // Configure vault in Strategy
  await strategy.configureVaultDefault(almVault.address);
  console.log("Vault configured in Strategy");

  console.log("\nDeployment completed!");
  console.log("===============================");
  console.log("PriceGuard:", priceGuard.address);
  console.log("PairQuoter:", pairQuoter.address);
  console.log("FeeDistributor:", feeDistributor.address);
  console.log("SwapAdapter:", swapAdapter.address);
  console.log("FixedRatioStrategy:", strategy.address);
  console.log("ALMVault:", almVault.address);
  console.log("===============================");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
