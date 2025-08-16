// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

interface IStrategy {
    function checkRebalance(address vaultAddress) external view returns (bool);
    function executeRebalance(address vaultAddress) external;
    function getStrategyName() external pure returns (string memory);
    // Add other common functions for all strategies as needed
}

