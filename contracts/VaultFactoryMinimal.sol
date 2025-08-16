// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./ALMVaultDirect.sol";

/**
 * @title VaultFactoryMinimal
 * @notice Minimal factory contract for deploying ALM vault pools
 * @dev Optimized for size - contains only essential functions
 */
contract VaultFactoryMinimal is Ownable {
    
    // ============================================
    // STATE VARIABLES
    // ============================================
    
    address[] public deployedVaults;
    address public fixedRatioStrategy;
    address public dynamicStrategy;
    
    // Supporting contracts
    address public swapAdapter;
    address public pairQuoter;
    address public feeDistributor;
    address public priceGuard;
    
    // ============================================
    // EVENTS
    // ============================================
    
    event VaultCreated(address indexed vaultAddress, address indexed strategy, address indexed owner);

    // ============================================
    // CONSTRUCTOR
    // ============================================

    constructor(
        address _swapAdapter,
        address _pairQuoter,
        address _feeDistributor,
        address _priceGuard
    ) Ownable(msg.sender) {
        swapAdapter = _swapAdapter;
        pairQuoter = _pairQuoter;
        feeDistributor = _feeDistributor;
        priceGuard = _priceGuard;
    }

    // ============================================
    // INITIALIZATION
    // ============================================

    function initializeStrategies(
        address _fixedRatioStrategy,
        address _dynamicStrategy
    ) external onlyOwner {
        fixedRatioStrategy = _fixedRatioStrategy;
        dynamicStrategy = _dynamicStrategy;
    }

    // ============================================
    // VAULT CREATION (NEW PATTERN WITH PROPER OWNERSHIP)
    // ============================================

    /**
     * @notice Create vault with fixed ratio strategy with specified owner and keeper
     * @param _token0 First token address
     * @param _token1 Second token address
     * @param _dexRouter DEX router address
     * @param _lpToken LP token address
     * @param _keeper Keeper address (zero address for permissionless rebalancing)
     * @param _owner Vault owner address (zero address defaults to msg.sender)
     * @return address of created vault
     */
    function createVaultWithFixedRatio(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper,
        address _owner
    ) external onlyOwner returns (address) {
        // If no owner specified, use msg.sender (the caller)
        address vaultOwner = _owner == address(0) ? msg.sender : _owner;
        
        ALMVaultDirect newVault = new ALMVaultDirect(
            _token0,
            _token1,
            _dexRouter,
            _lpToken,
            fixedRatioStrategy,
            swapAdapter,
            pairQuoter,
            feeDistributor,
            priceGuard,
            _keeper,
            vaultOwner
        );

        deployedVaults.push(address(newVault));
        emit VaultCreated(address(newVault), fixedRatioStrategy, vaultOwner);
        return address(newVault);
    }

    /**
     * @notice Create vault with dynamic strategy with specified owner and keeper
     * @param _token0 First token address
     * @param _token1 Second token address
     * @param _dexRouter DEX router address
     * @param _lpToken LP token address
     * @param _keeper Keeper address (zero address for permissionless rebalancing)
     * @param _owner Vault owner address (zero address defaults to msg.sender)
     * @return address of created vault
     */
    function createVaultWithDynamicStrategy(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper,
        address _owner
    ) external onlyOwner returns (address) {
        // If no owner specified, use msg.sender (the caller)
        address vaultOwner = _owner == address(0) ? msg.sender : _owner;
        
        ALMVaultDirect newVault = new ALMVaultDirect(
            _token0,
            _token1,
            _dexRouter,
            _lpToken,
            dynamicStrategy,
            swapAdapter,
            pairQuoter,
            feeDistributor,
            priceGuard,
            _keeper,
            vaultOwner
        );

        deployedVaults.push(address(newVault));
        emit VaultCreated(address(newVault), dynamicStrategy, vaultOwner);
        return address(newVault);
    }

    // ============================================
    // CONVENIENCE FUNCTIONS
    // ============================================

    /**
     * @notice Create vault with fixed ratio strategy using factory owner as vault owner
     * @dev Convenience function - factory owner becomes vault owner, no keeper set (permissionless)
     */
    function createFixedRatioVault(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken
    ) external onlyOwner returns (address) {
        return _createVaultWithFixedRatio(_token0, _token1, _dexRouter, _lpToken, address(0), owner());
    }

    /**
     * @notice Create vault with dynamic strategy using factory owner as vault owner
     * @dev Convenience function - factory owner becomes vault owner, no keeper set (permissionless)
     */
    function createDynamicVault(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken
    ) external onlyOwner returns (address) {
        return _createVaultWithDynamicStrategy(_token0, _token1, _dexRouter, _lpToken, address(0), owner());
    }

    /**
     * @notice Create vault with fixed ratio strategy using caller as vault owner
     * @dev Convenience function - caller becomes vault owner, specified keeper
     */
    function createFixedRatioVaultWithKeeper(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper
    ) external onlyOwner returns (address) {
        return _createVaultWithFixedRatio(_token0, _token1, _dexRouter, _lpToken, _keeper, msg.sender);
    }

    /**
     * @notice Create vault with dynamic strategy using caller as vault owner
     * @dev Convenience function - caller becomes vault owner, specified keeper
     */
    function createDynamicVaultWithKeeper(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper
    ) external onlyOwner returns (address) {
        return _createVaultWithDynamicStrategy(_token0, _token1, _dexRouter, _lpToken, _keeper, msg.sender);
    }

    // ============================================
    // INTERNAL FUNCTIONS
    // ============================================

    function _createVaultWithFixedRatio(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper,
        address _owner
    ) internal returns (address) {
        ALMVaultDirect newVault = new ALMVaultDirect(
            _token0,
            _token1,
            _dexRouter,
            _lpToken,
            fixedRatioStrategy,
            swapAdapter,
            pairQuoter,
            feeDistributor,
            priceGuard,
            _keeper,
            _owner
        );

        deployedVaults.push(address(newVault));
        emit VaultCreated(address(newVault), fixedRatioStrategy, _owner);
        return address(newVault);
    }

    function _createVaultWithDynamicStrategy(
        address _token0,
        address _token1,
        address _dexRouter,
        address _lpToken,
        address _keeper,
        address _owner
    ) internal returns (address) {
        ALMVaultDirect newVault = new ALMVaultDirect(
            _token0,
            _token1,
            _dexRouter,
            _lpToken,
            dynamicStrategy,
            swapAdapter,
            pairQuoter,
            feeDistributor,
            priceGuard,
            _keeper,
            _owner
        );

        deployedVaults.push(address(newVault));
        emit VaultCreated(address(newVault), dynamicStrategy, _owner);
        return address(newVault);
    }

    // ============================================
    // VIEW FUNCTIONS
    // ============================================

    function getDeployedVaults() external view returns (address[] memory) {
        return deployedVaults;
    }

    function getTotalVaults() external view returns (uint256) {
        return deployedVaults.length;
    }

    /**
     * @notice Get vault info including owner and keeper
     * @param vaultAddress Address of the vault
     * @return owner Vault owner address
     * @return keeper Vault keeper address
     * @return isPermissionless Whether rebalancing is permissionless
     */
    function getVaultInfo(address vaultAddress) external view returns (
        address owner,
        address keeper,
        bool isPermissionless
    ) {
        ALMVaultDirect vault = ALMVaultDirect(vaultAddress);
        owner = vault.owner();
        (keeper, isPermissionless) = vault.getKeeperInfo();
    }
}
