const { expect } = require("chai");
const { ethers, upgrades } = require("hardhat");

describe("ALM Portfolio Tracker", function () {
  let owner, user1, user2;
  let almVault, strategy, swapAdapter, pairQuoter, feeDistributor, priceGuard;
  let token0, token1, lpToken, router;

  beforeEach(async function () {
    [owner, user1, user2] = await ethers.getSigners();

    // Deploy mock tokens
    const ERC20Mock = await ethers.getContractFactory("ERC20Mock");
    token0 = await ERC20Mock.deploy("Token0", "TK0", ethers.utils.parseEther("1000000"));
    token1 = await ERC20Mock.deploy("Token1", "TK1", ethers.utils.parseEther("1000000"));
    
    // Deploy mock router and LP token
    // Note: You'll need to create mock contracts for testing
    
    // Deploy auxiliary contracts
    const PriceGuard = await ethers.getContractFactory("PriceGuard");
    priceGuard = await PriceGuard.deploy();

    const PairQuoter = await ethers.getContractFactory("PairQuoter");
    pairQuoter = await PairQuoter.deploy();

    const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
    feeDistributor = await FeeDistributor.deploy();

    const SwapAdapter = await ethers.getContractFactory("SwapAdapter");
    swapAdapter = await SwapAdapter.deploy(router.address);

    const FixedRatioStrategy = await ethers.getContractFactory("FixedRatioStrategy");
    strategy = await FixedRatioStrategy.deploy();

    // Deploy ALMVault
    const ALMVault = await ethers.getContractFactory("ALMVault");
    almVault = await upgrades.deployProxy(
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
          token0.address,
          token1.address,
          router.address,
          lpToken.address
        ],
        unsafeAllow: ['constructor']
      }
    );
  });

  describe("Deployment", function () {
    it("Should deploy all contracts correctly", async function () {
      expect(almVault.address).to.be.properAddress;
      expect(strategy.address).to.be.properAddress;
      expect(swapAdapter.address).to.be.properAddress;
      expect(pairQuoter.address).to.be.properAddress;
      expect(feeDistributor.address).to.be.properAddress;
      expect(priceGuard.address).to.be.properAddress;
    });

    it("Should initialize with correct parameters", async function () {
      expect(await almVault.token0()).to.equal(token0.address);
      expect(await almVault.token1()).to.equal(token1.address);
      expect(await almVault.currentStrategy()).to.equal(strategy.address);
    });
  });

  describe("Access Control", function () {
    it("Should grant admin role to deployer", async function () {
      const DEFAULT_ADMIN_ROLE = await almVault.DEFAULT_ADMIN_ROLE();
      expect(await almVault.hasRole(DEFAULT_ADMIN_ROLE, owner.address)).to.be.true;
    });

    it("Should grant keeper role to deployer", async function () {
      const KEEPER_ROLE = await almVault.KEEPER_ROLE();
      expect(await almVault.hasRole(KEEPER_ROLE, owner.address)).to.be.true;
    });
  });

  describe("Deposits", function () {
    beforeEach(async function () {
      // Setup: whitelist vault, configure fees, etc.
      await swapAdapter.whitelistVault(almVault.address);
      await feeDistributor.configureVault(almVault.address, 10, 10, 20, 1000);
      await priceGuard.configureDefaultPair(lpToken.address);
    });

    it("Should allow deposits with both tokens", async function () {
      const amount0 = ethers.utils.parseEther("100");
      const amount1 = ethers.utils.parseEther("100");

      await token0.approve(almVault.address, amount0);
      await token1.approve(almVault.address, amount1);

      await expect(almVault.deposit(amount0, amount1))
        .to.emit(almVault, "Deposit")
        .withArgs(owner.address, amount0, amount1, anyValue);
    });

    it("Should allow single-sided deposits", async function () {
      const amount = ethers.utils.parseEther("100");

      await token0.approve(almVault.address, amount);

      await expect(almVault.depositSingleSided(token0.address, amount))
        .to.emit(almVault, "SingleSidedDeposit")
        .withArgs(owner.address, token0.address, amount, anyValue);
    });
  });

  describe("Withdrawals", function () {
    it("Should allow withdrawals", async function () {
      // First deposit
      const amount0 = ethers.utils.parseEther("100");
      const amount1 = ethers.utils.parseEther("100");

      await token0.approve(almVault.address, amount0);
      await token1.approve(almVault.address, amount1);
      await almVault.deposit(amount0, amount1);

      // Get user shares
      const userPosition = await almVault.userPositions(owner.address);
      const shares = userPosition.shares;

      // Withdraw half
      const withdrawShares = shares.div(2);
      await expect(almVault.withdraw(withdrawShares))
        .to.emit(almVault, "Withdraw");
    });
  });

  describe("Strategy", function () {
    it("Should check rebalance conditions", async function () {
      await strategy.configureVaultDefault(almVault.address);
      const needsRebalance = await strategy.checkRebalance(almVault.address);
      expect(needsRebalance).to.be.a('boolean');
    });
  });

  describe("Pause Functionality", function () {
    it("Should pause deposits", async function () {
      await almVault.pauseFunction(
        almVault.DEPOSIT_SELECTOR(),
        "Testing pause"
      );

      await expect(
        almVault.deposit(100, 100)
      ).to.be.revertedWith("PausableVault: Deposits paused");
    });
  });
});
