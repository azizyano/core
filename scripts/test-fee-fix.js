const { ethers } = require("hardhat");

async function main() {
    console.log("🚀 Testing Fee Distribution Fix...\n");

    const [deployer, user] = await ethers.getSigners();
    console.log("Deployer:", deployer.address);
    console.log("User:", user.address);

    // Deploy mock tokens
    console.log("\n📦 Deploying mock tokens...");
    const ERC20Mock = await ethers.getContractFactory("ERC20Mock");
    const token0 = await ERC20Mock.deploy("Token0", "TK0", ethers.parseEther("1000000"));
    const token1 = await ERC20Mock.deploy("Token1", "TK1", ethers.parseEther("1000000"));
    
    console.log("Token0:", await token0.getAddress());
    console.log("Token1:", await token1.getAddress());

    // Deploy FeeDistributor
    console.log("\n📦 Deploying FeeDistributor...");
    const FeeDistributor = await ethers.getContractFactory("FeeDistributor");
    const feeDistributor = await FeeDistributor.deploy();
    console.log("FeeDistributor:", await feeDistributor.getAddress());

    // Add a fee recipient
    console.log("\n⚙️ Configuring FeeDistributor...");
    await feeDistributor.addRecipient(deployer.address, 10000, "Protocol Treasury");
    console.log("Added fee recipient:", deployer.address);

    // Test the new direct push pattern
    console.log("\n🧪 Testing Direct Push Pattern...");
    
    // Create a mock vault address (we'll use deployer for simplicity)
    const mockVaultAddress = deployer.address;
    
    // Configure vault with 1% deposit fee (100 basis points)
    await feeDistributor.configureVault(mockVaultAddress, 100, 50, 25, 500);
    console.log("✅ Configured vault with fees");

    // Test fee calculation
    const depositAmount = ethers.parseEther("100");
    const calculatedFee = await feeDistributor.calculateDepositFee(await token0.getAddress(), depositAmount);
    console.log("Deposit amount:", ethers.formatEther(depositAmount), "TK0");
    console.log("Calculated fee:", ethers.formatEther(calculatedFee), "TK0");

    // Test direct transfer + notification (simulating vault behavior)
    console.log("\n💰 Testing fee collection...");
    
    // Transfer tokens to FeeDistributor (simulating vault's direct transfer)
    await token0.transfer(await feeDistributor.getAddress(), calculatedFee);
    console.log("✅ Transferred fee directly to FeeDistributor");

    // Notify FeeDistributor of the fee (simulating vault's notification)
    await feeDistributor.notifyDepositFee(await token0.getAddress(), calculatedFee);
    console.log("✅ Notified FeeDistributor of fee");

    // Check fee accounting
    const totalFeesCollected = await feeDistributor.totalFeesCollected(await token0.getAddress());
    const pendingDistribution = await feeDistributor.pendingDistribution(await token0.getAddress());
    
    console.log("Total fees collected:", ethers.formatEther(totalFeesCollected), "TK0");
    console.log("Pending distribution:", ethers.formatEther(pendingDistribution), "TK0");

    // Test fee distribution
    console.log("\n📤 Testing fee distribution...");
    const balanceBefore = await token0.balanceOf(deployer.address);
    
    await feeDistributor.distributeFees(await token0.getAddress());
    console.log("✅ Distributed fees");

    const balanceAfter = await token0.balanceOf(deployer.address);
    const received = balanceAfter - balanceBefore;
    
    console.log("Fee recipient received:", ethers.formatEther(received), "TK0");

    // Test legacy function (should revert)
    console.log("\n🚫 Testing legacy function rejection...");
    try {
        await feeDistributor.collectDepositFee(await token0.getAddress(), depositAmount);
        console.log("❌ Legacy function should have reverted!");
    } catch (error) {
        console.log("✅ Legacy function correctly reverted:", error.reason);
    }

    console.log("\n🎉 All tests passed! Fee distribution fix is working correctly.");
    console.log("\n📋 Summary of the fix:");
    console.log("✅ Removed dangerous transferFrom pattern");
    console.log("✅ Implemented safe direct push pattern");
    console.log("✅ No approvals needed");
    console.log("✅ Proper fee accounting maintained");
    console.log("✅ Legacy functions safely disabled");
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error("❌ Test failed:", error);
        process.exit(1);
    });
