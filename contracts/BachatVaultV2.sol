// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title BachatVaultV2
/// @notice Personal USDC savings vaults with an optional early-withdrawal commitment fee.
/// @dev All token amounts use USDC's native 6-decimal units. No protocol owner or upgrade mechanism.
/// @dev USDC's issuer can block an address. If this contract address is blocked,
///      transfers out fail, so claims, deposit refunds and withdrawals requiring
///      those transfers cannot complete until the issuer lifts the block. Failed
///      transfers roll back accounting safely; nothing can bypass an issuer-level
///      freeze. There is intentionally no admin or circuit breaker.
contract BachatVaultV2 is ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice The standard ERC-20 USDC contract used by every vault.
    IERC20 public immutable usdc;
    /// @notice The only address authorized to claim accrued fees; cannot be changed.
    address public immutable feeRecipient;
    /// @notice Early-withdrawal fee in basis points (2%).
    uint256 public constant FEE_BPS = 200;
    /// @notice Number of vaults created; valid IDs start at one.
    uint256 public totalVaults;
    /// @notice USDC fees reserved for the fee recipient, in native token units.
    uint256 public accruedFees;

    struct Vault {
        address owner;
        string goalName;
        uint256 targetAmount;
        uint256 unlockTime;
        uint256 balance;
        bool withdrawn;
    }

    /// @notice Vault data indexed by vault ID; an unknown ID returns default values.
    mapping(uint256 => Vault) public vaults;
    /// @notice Vault IDs created by each user, indexed by position.
    mapping(address => uint256[]) public userVaults;

    event VaultCreated(
        uint256 indexed vaultId,
        address indexed owner,
        string goalName,
        uint256 targetAmount,
        uint256 unlockTime
    );
    /// @dev Amount is the actual balance increase credited to the vault.
    event Deposited(uint256 indexed vaultId, uint256 amount);
    event Withdrawn(uint256 indexed vaultId, uint256 payout, uint256 fee);
    event FeesClaimed(address indexed recipient, uint256 amount);

    error NotOwner(uint256 vaultId, address caller, address owner);
    error ZeroAddress(address token, address recipient);
    error InvalidToken(address token);
    error ZeroAmount(uint256 vaultId, uint256 amount);
    error InvalidVaultId(uint256 vaultId);
    error AlreadyWithdrawn(uint256 vaultId);
    error NotFeeRecipient(address caller, address recipient);
    error NoAccruedFees(address caller, uint256 amount);
    error UnexpectedTransferAmount(uint256 expected, uint256 received);

    /// @notice Sets the immutable token and fee recipient.
    /// @param _usdc Standard ERC-20 USDC contract address.
    /// @param _feeRecipient Nonzero address authorized to claim accrued fees.
    constructor(address _usdc, address _feeRecipient) {
        if (_usdc == address(0) || _feeRecipient == address(0)) revert ZeroAddress(_usdc, _feeRecipient);
        if (_usdc.code.length == 0) revert InvalidToken(_usdc);

        usdc = IERC20(_usdc);
        feeRecipient = _feeRecipient;
    }

    /// @notice Creates a savings vault owned by the caller without moving any tokens.
    /// @param goalName Descriptive goal name; may be empty.
    /// @param targetAmount Optional target in USDC base units; zero disables the target.
    /// @param unlockTime Optional Unix timestamp; zero disables the date commitment.
    /// @return vaultId The newly created vault's one-based ID.
    function createVault(
        string calldata goalName,
        uint256 targetAmount,
        uint256 unlockTime
    ) external nonReentrant returns (uint256 vaultId) {
        vaultId = totalVaults + 1;
        totalVaults = vaultId;

        vaults[vaultId] = Vault({
            owner: msg.sender,
            goalName: goalName,
            targetAmount: targetAmount,
            unlockTime: unlockTime,
            balance: 0,
            withdrawn: false
        });

        userVaults[msg.sender].push(vaultId);

        emit VaultCreated(vaultId, msg.sender, goalName, targetAmount, unlockTime);
    }

    /// @notice Deposits the caller's approved USDC into any open vault, including another user's.
    /// @dev Credits and emits only the actual tokens received, not the requested amount.
    ///      The balance delta must be measured around the transfer; the reentrancy guard
    ///      prevents other state-changing entry points from interleaving with that measurement.
    /// @param vaultId Existing vault ID that has not been withdrawn.
    /// @param amount Nonzero amount to transfer, in USDC base units.
    function deposit(uint256 vaultId, uint256 amount) external nonReentrant {
        _requireValidVault(vaultId);
        if (amount == 0) revert ZeroAmount(vaultId, amount);

        Vault storage vault = vaults[vaultId];
        if (vault.withdrawn) revert AlreadyWithdrawn(vaultId);

        uint256 balanceBefore = usdc.balanceOf(address(this));
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        uint256 balanceAfter = usdc.balanceOf(address(this));
        if (balanceAfter < balanceBefore) revert UnexpectedTransferAmount(amount, 0);
        uint256 received = balanceAfter - balanceBefore;
        if (received == 0) revert ZeroAmount(vaultId, received);

        vault.balance += received;

        emit Deposited(vaultId, received);
    }

    /// @notice Closes the caller's vault and pays its entire balance less any early-withdrawal fee.
    /// @dev An unlock date takes precedence over the target. Without a date, only an unmet
    ///      nonzero target is early. Fees round down to USDC base units and remain here until
    ///      claimed; this function never transfers to or calls the fee recipient separately.
    ///      Empty vaults may be closed and no zero-value token transfer is attempted.
    /// @param vaultId Existing vault ID owned by the caller that has not been withdrawn.
    function withdraw(uint256 vaultId) external nonReentrant {
        _requireValidVault(vaultId);

        Vault storage vault = vaults[vaultId];
        if (msg.sender != vault.owner) revert NotOwner(vaultId, msg.sender, vault.owner);
        if (vault.withdrawn) revert AlreadyWithdrawn(vaultId);

        (uint256 payout, uint256 fee,) = _previewWithdraw(vault);

        vault.withdrawn = true;
        vault.balance = 0;
        accruedFees += fee;

        if (payout != 0) {
            usdc.safeTransfer(vault.owner, payout);
        }

        emit Withdrawn(vaultId, payout, fee);
    }

    /// @notice Transfers all accrued fees to the immutable fee recipient.
    /// @dev Only the fee recipient may call. Accounting is cleared before the transfer;
    ///      a failed transfer reverts the entire claim and leaves accrued fees intact.
    function claimFees() external nonReentrant {
        if (msg.sender != feeRecipient) revert NotFeeRecipient(msg.sender, feeRecipient);

        uint256 amount = accruedFees;
        if (amount == 0) revert NoAccruedFees(msg.sender, amount);

        accruedFees = 0;
        usdc.safeTransfer(feeRecipient, amount);

        emit FeesClaimed(feeRecipient, amount);
    }

    /// @notice Quotes a full withdrawal using the vault's current balance and block timestamp.
    /// @dev Does not check caller ownership. A withdrawn vault returns (0, 0, false).
    ///      A quote does not guarantee the owner's USDC transfer will succeed.
    /// @param vaultId Existing vault ID to preview.
    /// @return payout USDC base units payable to the vault owner.
    /// @return fee USDC base units retained as accrued fees, rounded down.
    /// @return isEarly Whether the open vault's commitment is currently unmet under the fee rule.
    function previewWithdraw(uint256 vaultId)
        external
        view
        returns (uint256 payout, uint256 fee, bool isEarly)
    {
        _requireValidVault(vaultId);
        return _previewWithdraw(vaults[vaultId]);
    }

    /// @notice Returns all stored vault details, preserving V1's default values for an unknown ID.
    /// @param vaultId Vault ID to look up.
    /// @return The vault details, including current credited balance and withdrawal status.
    function getVault(uint256 vaultId) external view returns (Vault memory) {
        return vaults[vaultId];
    }

    /// @notice Returns all vault IDs created by a user, including already-withdrawn vaults.
    /// @param user Address whose created vaults should be returned.
    /// @return The user's vault IDs in creation order.
    function getUserVaults(address user) external view returns (uint256[] memory) {
        return userVaults[user];
    }

    function _requireValidVault(uint256 vaultId) private view {
        if (vaultId == 0 || vaultId > totalVaults) revert InvalidVaultId(vaultId);
    }

    function _previewWithdraw(Vault storage vault)
        private
        view
        returns (uint256 payout, uint256 fee, bool isEarly)
    {
        if (vault.withdrawn) return (0, 0, false);

        uint256 balance = vault.balance;
        if (vault.unlockTime != 0) {
            isEarly = block.timestamp < vault.unlockTime;
        } else if (vault.targetAmount != 0) {
            isEarly = balance < vault.targetAmount;
        }

        if (isEarly) {
            // FEE_BPS is fixed at 200, which divides 10,000 exactly. This is
            // floor(balance * 200 / 10_000) without intermediate overflow.
            fee = balance / (10_000 / FEE_BPS);
        }
        payout = balance - fee;
    }
}
