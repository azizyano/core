// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title PausableGuard
 * @notice Emergency pause functionality for ALM vaults and strategies
 * @dev Implements role-based pause controls with granular function pausing
 */
contract PausableGuard is AccessControl, Pausable {
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");
    
    // Granular pause states
    mapping(bytes4 => bool) public functionPaused;
    
    // Global pause override
    bool public globalPause;
    
    // Pause reasons for audit trail
    mapping(uint256 => string) public pauseReasons;
    uint256 public pauseCounter;
    
    // Events
    event FunctionPaused(bytes4 indexed selector, string reason);
    event FunctionUnpaused(bytes4 indexed selector);
    event GlobalPauseActivated(string reason);
    event GlobalPauseDeactivated();
    event EmergencyActionExecuted(address indexed executor, string action);
    
    modifier whenFunctionNotPaused(bytes4 selector) {
        require(!functionPaused[selector] && !globalPause, "PausableGuard: Function paused");
        _;
    }
    
    modifier onlyEmergency() {
        require(hasRole(EMERGENCY_ROLE, msg.sender), "PausableGuard: Not emergency role");
        _;
    }
    
    constructor() {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(EMERGENCY_ROLE, msg.sender);
    }
    
    /**
     * @notice Pause a specific function
     * @param selector Function selector to pause
     * @param reason Reason for pausing
     */
    function pauseFunction(bytes4 selector, string calldata reason) external onlyRole(PAUSER_ROLE) {
        require(!functionPaused[selector], "PausableGuard: Already paused");
        
        functionPaused[selector] = true;
        pauseCounter++;
        pauseReasons[pauseCounter] = reason;
        
        emit FunctionPaused(selector, reason);
    }
    
    /**
     * @notice Unpause a specific function
     * @param selector Function selector to unpause
     */
    function unpauseFunction(bytes4 selector) external onlyRole(PAUSER_ROLE) {
        require(functionPaused[selector], "PausableGuard: Not paused");
        
        functionPaused[selector] = false;
        emit FunctionUnpaused(selector);
    }
    
    /**
     * @notice Activate global pause
     * @param reason Reason for global pause
     */
    function activateGlobalPause(string calldata reason) external onlyRole(EMERGENCY_ROLE) {
        require(!globalPause, "PausableGuard: Already globally paused");
        
        globalPause = true;
        pauseCounter++;
        pauseReasons[pauseCounter] = reason;
        
        emit GlobalPauseActivated(reason);
    }
    
    /**
     * @notice Deactivate global pause
     */
    function deactivateGlobalPause() external onlyRole(EMERGENCY_ROLE) {
        require(globalPause, "PausableGuard: Not globally paused");
        
        globalPause = false;
        emit GlobalPauseDeactivated();
    }
    
    /**
     * @notice Pause all functions in a list
     * @param selectors Array of function selectors
     * @param reason Reason for pausing
     */
    function pauseMultipleFunctions(
        bytes4[] memory selectors,
        string calldata reason
    ) internal onlyRole(PAUSER_ROLE) {
        for (uint256 i = 0; i < selectors.length; i++) {
            if (!functionPaused[selectors[i]]) {
                functionPaused[selectors[i]] = true;
                emit FunctionPaused(selectors[i], reason);
            }
        }
        
        pauseCounter++;
        pauseReasons[pauseCounter] = reason;
    }
    
    /**
     * @notice Unpause all functions in a list
     * @param selectors Array of function selectors
     */
    function unpauseMultipleFunctions(bytes4[] memory selectors) internal onlyRole(PAUSER_ROLE) {
        for (uint256 i = 0; i < selectors.length; i++) {
            if (functionPaused[selectors[i]]) {
                functionPaused[selectors[i]] = false;
                emit FunctionUnpaused(selectors[i]);
            }
        }
    }
    
    /**
     * @notice Check if a function is paused
     * @param selector Function selector to check
     * @return isPaused True if function is paused
     */
    function isFunctionPaused(bytes4 selector) external view returns (bool) {
        return functionPaused[selector] || globalPause;
    }
    
    /**
     * @notice Get the last pause reason
     * @return reason Last pause reason
     */
    function getLastPauseReason() external view returns (string memory) {
        return pauseReasons[pauseCounter];
    }
    
    /**
     * @notice Emergency function to be inherited by vaults
     * @dev This should be overridden in inheriting contracts
     */
    function emergencyAction(string calldata action) external virtual onlyEmergency {
        emit EmergencyActionExecuted(msg.sender, action);
    }
}

/**
 * @title PausableVault
 * @notice Base contract for pausable vaults
 * @dev Inherit this in your vault contracts for pause functionality
 */
abstract contract PausableVault is PausableGuard {
    // Common function selectors that can be paused
    bytes4 public constant DEPOSIT_SELECTOR = bytes4(keccak256("deposit(uint256,uint256)"));
    bytes4 public constant WITHDRAW_SELECTOR = bytes4(keccak256("withdraw(uint256)"));
    bytes4 public constant REBALANCE_SELECTOR = bytes4(keccak256("rebalance()"));
    
    /**
     * @notice Modifier to check if deposits are paused
     */
    modifier whenDepositsNotPaused() {
        require(!functionPaused[DEPOSIT_SELECTOR] && !globalPause, "PausableVault: Deposits paused");
        _;
    }
    
    /**
     * @notice Modifier to check if withdrawals are paused
     */
    modifier whenWithdrawalsNotPaused() {
        require(!functionPaused[WITHDRAW_SELECTOR] && !globalPause, "PausableVault: Withdrawals paused");
        _;
    }
    
    /**
     * @notice Modifier to check if rebalancing is paused
     */
    modifier whenRebalanceNotPaused() {
        require(!functionPaused[REBALANCE_SELECTOR] && !globalPause, "PausableVault: Rebalancing paused");
        _;
    }
    
    /**
     * @notice Pause all vault operations
     * @param reason Reason for pausing
     */
    function pauseAllVaultOperations(string calldata reason) external onlyRole(PAUSER_ROLE) {
        bytes4[] memory selectors = new bytes4[](3);
        selectors[0] = DEPOSIT_SELECTOR;
        selectors[1] = WITHDRAW_SELECTOR;
        selectors[2] = REBALANCE_SELECTOR;
        
        pauseMultipleFunctions(selectors, reason);
    }
    
    /**
     * @notice Unpause all vault operations
     */
    function unpauseAllVaultOperations() external onlyRole(PAUSER_ROLE) {
        bytes4[] memory selectors = new bytes4[](3);
        selectors[0] = DEPOSIT_SELECTOR;
        selectors[1] = WITHDRAW_SELECTOR;
        selectors[2] = REBALANCE_SELECTOR;
        
        unpauseMultipleFunctions(selectors);
    }
}
