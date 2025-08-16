const fs = require('fs');
const path = require('path');

// Function to update pragma version in a file
function updatePragmaVersion(filePath) {
  try {
    let content = fs.readFileSync(filePath, 'utf8');
    
    // Replace pragma solidity ^0.8.20 with ^0.8.22
    const updatedContent = content.replace(
      /pragma solidity \^0\.8\.20;/g,
      'pragma solidity ^0.8.22;'
    );
    
    if (content !== updatedContent) {
      fs.writeFileSync(filePath, updatedContent);
      console.log(`Updated: ${path.basename(filePath)}`);
    }
  } catch (error) {
    console.error(`Error updating ${filePath}:`, error.message);
  }
}

// Function to recursively find all .sol files
function findSolFiles(dir, fileList = []) {
  const files = fs.readdirSync(dir);
  
  files.forEach(file => {
    const filePath = path.join(dir, file);
    const stat = fs.statSync(filePath);
    
    if (stat.isDirectory()) {
      // Skip node_modules
      if (file !== 'node_modules') {
        findSolFiles(filePath, fileList);
      }
    } else if (file.endsWith('.sol')) {
      fileList.push(filePath);
    }
  });
  
  return fileList;
}

// Main execution
const contractsDir = path.join(__dirname, '..', 'contracts');
const solFiles = findSolFiles(contractsDir);

console.log(`Found ${solFiles.length} Solidity files to update...`);

solFiles.forEach(updatePragmaVersion);

console.log('\nPragma version update complete!');
