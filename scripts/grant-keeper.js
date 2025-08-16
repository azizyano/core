// Grant keeper role script
const { ethers } = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  const [signer] = await ethers.getSigners();
  console.log("Granting KEEPER_ROLE to:", signer.address);

  // Load deployment
  const deploymentPath = path.join(__dirname, "..", "deployments", "minimal-deployment-latest.json");
  const deployment = JSON.parse(fs.readFileSync(deploymentPath, "utf8"));

  // Connect to vault
  const vault = await ethers.getContractAt("ALMVaultDirect", deployment.contracts.vault);
  
  // Get KEEPER_ROLE
  const KEEPER_ROLE = await vault.KEEPER_ROLE();
  console.log("KEEPER_ROLE hash:", KEEPER_ROLE);

  // Check current role
  const hasRole = await vault.hasRole(KEEPER_ROLE, signer.address);
  console.log("Currently has KEEPER_ROLE:", hasRole);

  if (!hasRole) {
    // Grant role
    console.log("Granting KEEPER_ROLE...");
    const tx = await vault.grantRole(KEEPER_ROLE, signer.address);
    await tx.wait();
    console.log("✅ KEEPER_ROLE granted!");
  } else {
    console.log("✅ Already has KEEPER_ROLE");
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
