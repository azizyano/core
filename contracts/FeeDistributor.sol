// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title FeeDistributor
 * @notice Collects and distributes protocol fees from ALM vaults
 * @dev Supports multiple fee recipients with configurable shares
 */
contract FeeDistributor is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    
    struct FeeRecipient {
        address recipient;
        uint256 share; // Basis points (10000 = 100%)
        string label;
    }
    
    struct FeeConfiguration {
        uint256 depositFeeBps;    // Fee on deposits
        uint256 withdrawFeeBps;   // Fee on withdrawals
        uint256 harvestFeeBps;    // Fee on harvests/rebalances
        uint256 performanceFeeBps; // Fee on profits
    }
    
    uint256 public constant BASIS_POINTS = 10000;
    uint256 public constant MAX_FEE = 1000; // 10% max fee
    
    // Vault => Fee configuration
    mapping(address => FeeConfiguration) public vaultFeeConfigs;
    
    // Token => Total fees collected
    mapping(address => uint256) public totalFeesCollected;
    
    // Token => Fees ready for distribution
    mapping(address => uint256) public pendingDistribution;
    
    // Fee recipients
    FeeRecipient[] public feeRecipients;
    uint256 public totalShares;
    
    // Whitelisted vaults
    mapping(address => bool) public whitelistedVaults;
    
    // Events
    event FeesCollected(
        address indexed vault,
        address indexed token,
        uint256 amount,
        string feeType
    );
    
    event FeesDistributed(
        address indexed token,
        address indexed recipient,
        uint256 amount
    );
    
    event VaultConfigured(
        address indexed vault,
        uint256 depositFee,
        uint256 withdrawFee,
        uint256 harvestFee,
        uint256 performanceFee
    );
    
    event RecipientAdded(address indexed recipient, uint256 share, string label);
    event RecipientRemoved(address indexed recipient);
    event RecipientUpdated(address indexed recipient, uint256 newShare);
    
    modifier onlyWhitelistedVault() {
        require(whitelistedVaults[msg.sender], "FeeDistributor: Caller not whitelisted");
        _;
    }
    
    constructor() Ownable(msg.sender) {}
    
    // ============================================
    // FEE CALCULATION FUNCTIONS (View Only)
    // ============================================
    
    /**
     * @notice Calculate deposit fee amount
     * @param amount Base amount for fee calculation
     * @return feeAmount Amount of fees to be collected
     * @dev First parameter (token) is unused but kept for interface compatibility
     */
    function calculateDepositFee(
        address /* token */,
        uint256 amount
    ) external view returns (uint256 feeAmount) {
        FeeConfiguration memory config = vaultFeeConfigs[msg.sender];
        if (config.depositFeeBps == 0) return 0;
        
        feeAmount = (amount * config.depositFeeBps) / BASIS_POINTS;
    }
    
    /**
     * @notice Calculate withdrawal fee amount
     * @param amount Base amount for fee calculation
     * @return feeAmount Amount of fees to be collected
     * @dev First parameter (token) is unused but kept for interface compatibility
     */
    function calculateWithdrawFee(
        address /* token */,
        uint256 amount
    ) external view returns (uint256 feeAmount) {
        FeeConfiguration memory config = vaultFeeConfigs[msg.sender];
        if (config.withdrawFeeBps == 0) return 0;
        
        feeAmount = (amount * config.withdrawFeeBps) / BASIS_POINTS;
    }
    
    /**
     * @notice Calculate harvest/rebalance fee amount
     * @param amount Base amount for fee calculation
     * @return feeAmount Amount of fees to be collected
     * @dev First parameter (token) is unused but kept for interface compatibility
     */
    function calculateHarvestFee(
        address /* token */,
        uint256 amount
    ) external view returns (uint256 feeAmount) {
        FeeConfiguration memory config = vaultFeeConfigs[msg.sender];
        if (config.harvestFeeBps == 0) return 0;
        
        feeAmount = (amount * config.harvestFeeBps) / BASIS_POINTS;
    }
    
    /**
     * @notice Calculate performance fee amount
     * @param profit Profit amount
     * @return feeAmount Amount of fees to be collected
     * @dev First parameter (token) is unused but kept for interface compatibility
     */
    function calculatePerformanceFee(
        address /* token */,
        uint256 profit
    ) external view returns (uint256 feeAmount) {
        FeeConfiguration memory config = vaultFeeConfigs[msg.sender];
        if (config.performanceFeeBps == 0 || profit == 0) return 0;
        
        feeAmount = (profit * config.performanceFeeBps) / BASIS_POINTS;
    }
    
    // ============================================
    // FEE NOTIFICATION FUNCTIONS (Direct Push Pattern)
    // ============================================
    
    /**
     * @notice Notify FeeDistributor of deposit fee received
     * @param token Token that was transferred
     * @param feeAmount Amount of fees received
     * @dev Vault should transfer tokens directly before calling this
     */
    function notifyDepositFee(
        address token,
        uint256 feeAmount
    ) external onlyWhitelistedVault {
        require(feeAmount > 0, "FeeDistributor: Zero fee amount");
        
        totalFeesCollected[token] += feeAmount;
        pendingDistribution[token] += feeAmount;
        
        emit FeesCollected(msg.sender, token, feeAmount, "deposit");
    }
    
    /**
     * @notice Notify FeeDistributor of withdrawal fee received
     * @param token Token that was transferred
     * @param feeAmount Amount of fees received
     * @dev Vault should transfer tokens directly before calling this
     */
    function notifyWithdrawFee(
        address token,
        uint256 feeAmount
    ) external onlyWhitelistedVault {
        require(feeAmount > 0, "FeeDistributor: Zero fee amount");
        
        totalFeesCollected[token] += feeAmount;
        pendingDistribution[token] += feeAmount;
        
        emit FeesCollected(msg.sender, token, feeAmount, "withdraw");
    }
    
    /**
     * @notice Notify FeeDistributor of harvest fee received
     * @param token Token that was transferred
     * @param feeAmount Amount of fees received
     * @dev Vault should transfer tokens directly before calling this
     */
    function notifyHarvestFee(
        address token,
        uint256 feeAmount
    ) external onlyWhitelistedVault {
        require(feeAmount > 0, "FeeDistributor: Zero fee amount");
        
        totalFeesCollected[token] += feeAmount;
        pendingDistribution[token] += feeAmount;
        
        emit FeesCollected(msg.sender, token, feeAmount, "harvest");
    }
    
    /**
     * @notice Notify FeeDistributor of performance fee received
     * @param token Token that was transferred
     * @param feeAmount Amount of fees received
     * @dev Vault should transfer tokens directly before calling this
     */
    function notifyPerformanceFee(
        address token,
        uint256 feeAmount
    ) external onlyWhitelistedVault {
        require(feeAmount > 0, "FeeDistributor: Zero fee amount");
        
        totalFeesCollected[token] += feeAmount;
        pendingDistribution[token] += feeAmount;
        
        emit FeesCollected(msg.sender, token, feeAmount, "performance");
    }
    
    // ============================================
    // LEGACY FUNCTIONS (Backward Compatibility)
    // ============================================
    
    /**
     * @notice Legacy deposit fee collection (DEPRECATED - Use calculateDepositFee + notifyDepositFee)
     * @dev This function is kept for backward compatibility but will always revert
     */
    function collectDepositFee(
        address /* token */,
        uint256 /* amount */
    ) external view onlyWhitelistedVault returns (uint256 /* feeAmount */) {
        revert("FeeDistributor: Use calculateDepositFee + direct transfer + notifyDepositFee");
    }
    
    /**
     * @notice Legacy withdraw fee collection (DEPRECATED - Use calculateWithdrawFee + notifyWithdrawFee)
     * @dev This function is kept for backward compatibility but will always revert
     */
    function collectWithdrawFee(
        address /* token */,
        uint256 /* amount */
    ) external view onlyWhitelistedVault returns (uint256 /* feeAmount */) {
        revert("FeeDistributor: Use calculateWithdrawFee + direct transfer + notifyWithdrawFee");
    }
    
    /**
     * @notice Legacy harvest fee collection (DEPRECATED - Use calculateHarvestFee + notifyHarvestFee)
     * @dev This function is kept for backward compatibility but will always revert
     */
    function collectHarvestFee(
        address /* token */,
        uint256 /* amount */
    ) external view onlyWhitelistedVault returns (uint256 /* feeAmount */) {
        revert("FeeDistributor: Use calculateHarvestFee + direct transfer + notifyHarvestFee");
    }
    
    /**
     * @notice Legacy performance fee collection (DEPRECATED - Use calculatePerformanceFee + notifyPerformanceFee)
     * @dev This function is kept for backward compatibility but will always revert
     */
    function collectPerformanceFee(
        address /* token */,
        uint256 /* profit */
    ) external view onlyWhitelistedVault returns (uint256 /* feeAmount */) {
        revert("FeeDistributor: Use calculatePerformanceFee + direct transfer + notifyPerformanceFee");
    }
    
    /**
     * @notice Distribute collected fees to recipients
     * @param token Token to distribute
     */
    function distributeFees(address token) external nonReentrant {
        uint256 amount = pendingDistribution[token];
        require(amount > 0, "FeeDistributor: No fees to distribute");
        require(feeRecipients.length > 0, "FeeDistributor: No recipients");
        
        pendingDistribution[token] = 0;
        
        for (uint256 i = 0; i < feeRecipients.length; i++) {
            FeeRecipient memory recipient = feeRecipients[i];
            uint256 recipientAmount = (amount * recipient.share) / totalShares;
            
            if (recipientAmount > 0) {
                IERC20(token).safeTransfer(recipient.recipient, recipientAmount);
                emit FeesDistributed(token, recipient.recipient, recipientAmount);
            }
        }
    }
    
    /**
     * @notice Distribute multiple tokens at once
     * @param tokens Array of tokens to distribute
     */
    function distributeMultiple(address[] calldata tokens) external nonReentrant {
        for (uint256 i = 0; i < tokens.length; i++) {
            if (pendingDistribution[tokens[i]] > 0) {
                this.distributeFees(tokens[i]);
            }
        }
    }
    
    // Admin functions
    
    /**
     * @notice Configure fees for a vault
     */
    function configureVault(
        address vault,
        uint256 depositFeeBps,
        uint256 withdrawFeeBps,
        uint256 harvestFeeBps,
        uint256 performanceFeeBps
    ) external onlyOwner {
        require(vault != address(0), "FeeDistributor: Invalid vault");
        require(depositFeeBps <= MAX_FEE, "FeeDistributor: Deposit fee too high");
        require(withdrawFeeBps <= MAX_FEE, "FeeDistributor: Withdraw fee too high");
        require(harvestFeeBps <= MAX_FEE, "FeeDistributor: Harvest fee too high");
        require(performanceFeeBps <= MAX_FEE * 2, "FeeDistributor: Performance fee too high"); // 20% max
        
        vaultFeeConfigs[vault] = FeeConfiguration({
            depositFeeBps: depositFeeBps,
            withdrawFeeBps: withdrawFeeBps,
            harvestFeeBps: harvestFeeBps,
            performanceFeeBps: performanceFeeBps
        });
        
        whitelistedVaults[vault] = true;
        
        emit VaultConfigured(vault, depositFeeBps, withdrawFeeBps, harvestFeeBps, performanceFeeBps);
    }
    
    /**
     * @notice Add a fee recipient
     */
    function addRecipient(
        address recipient,
        uint256 share,
        string calldata label
    ) external onlyOwner {
        require(recipient != address(0), "FeeDistributor: Invalid recipient");
        require(share > 0, "FeeDistributor: Invalid share");
        
        // Check if recipient already exists
        for (uint256 i = 0; i < feeRecipients.length; i++) {
            require(feeRecipients[i].recipient != recipient, "FeeDistributor: Recipient exists");
        }
        
        feeRecipients.push(FeeRecipient({
            recipient: recipient,
            share: share,
            label: label
        }));
        
        totalShares += share;
        
        emit RecipientAdded(recipient, share, label);
    }
    
    /**
     * @notice Remove a fee recipient
     */
    function removeRecipient(address recipient) external onlyOwner {
        for (uint256 i = 0; i < feeRecipients.length; i++) {
            if (feeRecipients[i].recipient == recipient) {
                totalShares -= feeRecipients[i].share;
                
                // Move last element to this position and pop
                feeRecipients[i] = feeRecipients[feeRecipients.length - 1];
                feeRecipients.pop();
                
                emit RecipientRemoved(recipient);
                return;
            }
        }
        revert("FeeDistributor: Recipient not found");
    }
    
    /**
     * @notice Update a recipient's share
     */
    function updateRecipientShare(address recipient, uint256 newShare) external onlyOwner {
        require(newShare > 0, "FeeDistributor: Invalid share");
        
        for (uint256 i = 0; i < feeRecipients.length; i++) {
            if (feeRecipients[i].recipient == recipient) {
                totalShares = totalShares - feeRecipients[i].share + newShare;
                feeRecipients[i].share = newShare;
                
                emit RecipientUpdated(recipient, newShare);
                return;
            }
        }
        revert("FeeDistributor: Recipient not found");
    }
    
    /**
     * @notice Remove vault from whitelist
     */
    function removeVault(address vault) external onlyOwner {
        whitelistedVaults[vault] = false;
        delete vaultFeeConfigs[vault];
    }
    
    /**
     * @notice Emergency token recovery
     */
    function recoverToken(address token, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(owner(), amount);
    }
    
    // View functions
    
    function getRecipientCount() external view returns (uint256) {
        return feeRecipients.length;
    }
    
    function getRecipient(uint256 index) external view returns (FeeRecipient memory) {
        require(index < feeRecipients.length, "FeeDistributor: Invalid index");
        return feeRecipients[index];
    }
    
    function getAllRecipients() external view returns (FeeRecipient[] memory) {
        return feeRecipients;
    }
    
    function getVaultFeeConfig(address vault) external view returns (FeeConfiguration memory) {
        return vaultFeeConfigs[vault];
    }
}