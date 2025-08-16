// Test script for interacting with deployed contracts
const { ethers } = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  console.log("🧪 Testing ALM Protocol Core Functions\n");

  // Load deployment info
  const deploymentPath = path.join(__dirname, "..", "deployments", "minimal-deployment-latest.json");
  if (!fs.existsSync(deploymentPath)) {
    console.error("❌ No deployment found. Run deploy-minimal.js first!");
    process.exit(1);
  }

  const deployment = JSON.parse(fs.readFileSync(deploymentPath, "utf8"));
  console.log("📄 Loaded deployment from:", deployment.timestamp);

  // Get signer
  const [signer] = await ethers.getSigners();
  console.log("👤 Testing with account:", signer.address);
  console.log("💰 Balance:", ethers.formatEther(await ethers.provider.getBalance(signer.address)), "ETH\n");

  // Connect to contracts
  const vault = await ethers.getContractAt("ALMVault", deployment.contracts.vault);
  const usdc = await ethers.getContractAt("IERC20", deployment.tokens.USDC.address);
  const wmetis = await ethers.getContractAt("IERC20", deployment.tokens.WMETIS.address);

  // Check token balances
  console.log("📊 Token Balances:");
  const usdcBalance = await usdc.balanceOf(signer.address);
  const wmetisBalance = await wmetis.balanceOf(signer.address);
  console.log("  USDC:", ethers.formatUnits(usdcBalance, deployment.tokens.USDC.decimals));
  console.log("  WMETIS:", ethers.formatUnits(wmetisBalance, deployment.tokens.WMETIS.decimals));

  // If no tokens, provide instructions
  if (usdcBalance == 0n && wmetisBalance == 0n) {
    console.log("\n⚠️  You don't have any tokens!");
    console.log("You need to get some test tokens first:");
    console.log("1. Get test WMETIS from a faucet");
    console.log("2. Swap some WMETIS for USDC on the DEX");
    console.log("3. Run this script again");
    return;
  }

  // Test deposit (small amount)
  console.log("\n🧪 Testing Deposit Function...");
  
  // Use small amounts for testing
  const testAmountUSDC = ethers.parseUnits("1", deployment.tokens.USDC.decimals);
  const testAmountWMETIS = ethers.parseUnits("0.001", deployment.tokens.WMETIS.decimals);

  // Check if we have enough balance
  if (usdcBalance >= testAmountUSDC && wmetisBalance >= testAmountWMETIS) {
    console.log("📝 Approving tokens...");
    
    // Approve tokens
    const approveUSDC = await usdc.approve(vault.target, testAmountUSDC);
    await approveUSDC.wait();
    console.log("✅ USDC approved");

    const approveWMETIS = await wmetis.approve(vault.target, testAmountWMETIS);
    await approveWMETIS.wait();
    console.log("✅ WMETIS approved");

    // Deposit
    console.log("\n💸 Depositing tokens...");
    console.log(`  USDC: ${ethers.formatUnits(testAmountUSDC, deployment.tokens.USDC.decimals)}`);
    console.log(`  WMETIS: ${ethers.formatUnits(testAmountWMETIS, deployment.tokens.WMETIS.decimals)}`);

    try {
      const depositTx = await vault.deposit(testAmountUSDC, testAmountWMETIS);
      const receipt = await depositTx.wait();
      console.log("✅ Deposit successful!");
      console.log("  Gas used:", receipt.gasUsed.toString());
      console.log("  Transaction:", receipt.hash);

      // Check user position
      console.log("\n📊 Your Position:");
      const position = await vault.getUserPosition(signer.address);
      console.log("  Shares:", position.shares.toString());
      console.log("  Value:", ethers.formatEther(position.value));
      console.log("  Deposits Count:", position.depositsCount.toString());

    } catch (error) {
      console.error("❌ Deposit failed:", error.message);
    }
  } else {
    console.log("⚠️  Insufficient balance for test deposit");
    console.log("  Required: 1 USDC + 0.001 WMETIS");
  }

  // Test single-sided deposit if we have WMETIS
  if (wmetisBalance >= testAmountWMETIS) {
    console.log("\n🧪 Testing Single-Sided Deposit...");
    
    const singleSideAmount = ethers.parseUnits("0.001", deployment.tokens.WMETIS.decimals);
    
    console.log("📝 Approving WMETIS for single-sided deposit...");
    const approveSingle = await wmetis.approve(vault.target, singleSideAmount);
    await approveSingle.wait();

    try {
      console.log("💸 Depositing single-sided WMETIS...");
      const singleDepositTx = await vault.depositSingleSided(
        deployment.tokens.WMETIS.address,
        singleSideAmount
      );
      const receipt = await singleDepositTx.wait();
      console.log("✅ Single-sided deposit successful!");
      console.log("  Gas used:", receipt.gasUsed.toString());
    } catch (error) {
      console.error("❌ Single-sided deposit failed:", error.message);
    }
  }

  // Check vault stats
  console.log("\n📈 Vault Statistics:");
  const vaultValue = await vault.getVaultValue();
  const totalShares = await vault.totalShares();
  const sharePrice = await vault.getSharePrice();

  console.log("  Total Value Locked:", ethers.formatEther(vaultValue));
  console.log("  Total Shares:", totalShares.toString());
  console.log("  Share Price:", ethers.formatEther(sharePrice));

  // Check if user has shares to withdraw
  const userPosition = await vault.userPositions(signer.address);
  if (userPosition.shares > 0n) {
    console.log("\n🧪 Testing Withdrawal...");
    console.log("  Your shares:", userPosition.shares.toString());
    
    // Withdraw half of shares
    const withdrawShares = userPosition.shares / 2n;
    if (withdrawShares > 0n) {
      try {
        console.log(`💸 Withdrawing ${withdrawShares} shares...`);
        const withdrawTx = await vault.withdraw(withdrawShares);
        const receipt = await withdrawTx.wait();
        console.log("✅ Withdrawal successful!");
        console.log("  Gas used:", receipt.gasUsed.toString());
        
        // Check balances after withdrawal
        const newUsdcBalance = await usdc.balanceOf(signer.address);
        const newWmetisBalance = await wmetis.balanceOf(signer.address);
        console.log("\n📊 New Token Balances:");
        console.log("  USDC:", ethers.formatUnits(newUsdcBalance, deployment.tokens.USDC.decimals));
        console.log("  WMETIS:", ethers.formatUnits(newWmetisBalance, deployment.tokens.WMETIS.decimals));
      } catch (error) {
        console.error("❌ Withdrawal failed:", error.message);
      }
    }
  }

  console.log("\n✅ Testing complete!");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
