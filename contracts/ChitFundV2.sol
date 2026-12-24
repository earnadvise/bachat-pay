// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title ChitFundV2
/// @notice Fixed-order USDC savings funds with deposits covering missed installments.
/// @dev All amounts are in USDC base units (6 decimals). There is no privileged role.
///      Deposits smaller than future dues do not guarantee full pots. Only standard,
///      exact-transfer USDC is supported; no native-currency payment path exists.
/// @dev USDC's issuer can block an address. If this contract address is blocked,
///      transfers out fail, so claims, deposit refunds and withdrawals requiring
///      those transfers cannot complete until the issuer lifts the block. Failed
///      transfers roll back accounting safely; nothing can bypass an issuer-level
///      freeze. There is intentionally no admin or circuit breaker.
contract ChitFundV2 is ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice ERC-20 USDC address, fixed at construction.
    address public immutable usdcToken;
    /// @notice Number of funds created; fund IDs start at one.
    uint256 public totalFunds;
    /// @notice Maximum roster size and number of rounds.
    uint256 public constant MAX_MEMBERS = 20;
    /// @notice Minimum duration of each round.
    uint256 public constant MIN_ROUND_DURATION = 1 hours;
    /// @notice Time allowed for every listed member to join.
    uint256 public constant JOIN_WINDOW = 7 days;

    enum FundState {
        Forming,
        Active,
        Completed,
        Cancelled
    }

    struct Fund {
        address creator;
        string name;
        uint256 installment;
        uint256 depositRounds;
        uint256 currentRound;
        uint256 totalRounds;
        uint256 roundDuration;
        uint256 roundDeadline;
        uint256 joinDeadline;
        uint256 joinedCount;
        FundState state;
        address[] members;
    }

    mapping(uint256 => Fund) internal _funds;
    /// @notice Remaining refundable deposit for a member of a fund.
    mapping(uint256 => mapping(address => uint256)) public deposit;
    /// @notice Whether a listed member has locked their joining deposit.
    mapping(uint256 => mapping(address => bool)) public joined;
    mapping(uint256 => mapping(uint256 => mapping(address => bool))) internal _paid;
    mapping(uint256 => mapping(uint256 => bool)) internal _disbursed;
    /// @notice Unreleased receipts for a round; zeroed when moved to pending claims.
    mapping(uint256 => mapping(uint256 => uint256)) public roundReceived;
    /// @notice Aggregate unclaimed pot proceeds belonging to an address.
    mapping(address => uint256) public pendingClaims;

    event FundCreated(
        uint256 indexed fundId,
        address indexed creator,
        string name,
        uint256 contributionAmount,
        uint256 totalRounds
    );
    event Joined(uint256 indexed fundId, address indexed member, uint256 amount);
    event FundStarted(uint256 indexed fundId, uint256 roundDeadline);
    event Contributed(uint256 indexed fundId, uint256 indexed round, address indexed member, uint256 amount);
    event DepositCovered(uint256 indexed fundId, uint256 indexed round, address indexed member, uint256 amount);
    event Disbursed(uint256 indexed fundId, uint256 indexed round, address indexed recipient, uint256 amount);
    event FundCompleted(uint256 indexed fundId);
    event Claimed(address indexed member, uint256 amount);
    event FundCancelled(uint256 indexed fundId);
    event DepositWithdrawn(uint256 indexed fundId, address indexed member, uint256 amount);

    error ZeroAddress(address account);
    error InvalidToken(address token);
    error ZeroAmount(uint256 amount);
    error InvalidMembers(uint256 memberCount, address duplicateMember);
    error InvalidDepositRounds(uint256 depositRounds, uint256 memberCount);
    error InvalidRoundDuration(uint256 roundDuration, uint256 minimumDuration);
    error InvalidFund(uint256 fundId);
    error FundNotForming(uint256 fundId, FundState state);
    error FundNotActive(uint256 fundId, FundState state);
    error FundNotOver(uint256 fundId, FundState state);
    error NotMember(uint256 fundId, address caller);
    error AlreadyJoined(uint256 fundId, address caller);
    error JoinWindowClosed(uint256 fundId, uint256 joinDeadline);
    error CancellationNotAllowed(uint256 fundId, address caller);
    error AlreadyPaid(uint256 fundId, uint256 round, address caller);
    error RoundNotComplete(uint256 fundId, uint256 round);
    error AlreadyDisbursed(uint256 fundId, uint256 round);
    error RoundDeadlineNotPassed(uint256 fundId, uint256 round, uint256 roundDeadline);
    error NothingToWithdraw(uint256 fundId, address caller);
    error UnexpectedTransferAmount(uint256 expected, uint256 received);

    /// @notice Fixes the ERC-20 USDC contract for all funds.
    /// @param _usdcToken Address of the standard 6-decimal USDC ERC-20 contract.
    constructor(address _usdcToken) {
        if (_usdcToken == address(0)) revert ZeroAddress(_usdcToken);
        if (_usdcToken.code.length == 0) revert InvalidToken(_usdcToken);
        usdcToken = _usdcToken;
    }

    /// @notice Creates a forming fund with an immutable roster and payout order.
    /// @param name Display name of the fund.
    /// @param contribution USDC base units owed by each member in every round.
    /// @param members Ordered roster of 2 to 20 distinct nonzero addresses.
    /// @param roundDuration Seconds allowed per round; at least one hour.
    /// @param depositRounds Installments locked at join, between one and the roster size.
    /// @return fundId The newly created fund's ID.
    function createFund(
        string calldata name,
        uint256 contribution,
        address[] calldata members,
        uint256 roundDuration,
        uint256 depositRounds
    ) external nonReentrant returns (uint256 fundId) {
        uint256 memberCount = members.length;
        if (memberCount < 2 || memberCount > MAX_MEMBERS) revert InvalidMembers(memberCount, address(0));
        if (contribution == 0) revert ZeroAmount(contribution);
        if (depositRounds == 0 || depositRounds > memberCount) revert InvalidDepositRounds(depositRounds, memberCount);
        if (roundDuration < MIN_ROUND_DURATION) revert InvalidRoundDuration(roundDuration, MIN_ROUND_DURATION);

        fundId = ++totalFunds;
        Fund storage fund = _funds[fundId];
        fund.creator = msg.sender;
        fund.name = name;
        fund.installment = contribution;
        fund.depositRounds = depositRounds;
        fund.totalRounds = memberCount;
        fund.roundDuration = roundDuration;
        fund.joinDeadline = block.timestamp + JOIN_WINDOW;
        fund.state = FundState.Forming;

        for (uint256 i = 0; i < memberCount; i++) {
            address member = members[i];
            if (member == address(0)) revert ZeroAddress(member);
            for (uint256 j = 0; j < i; j++) {
                if (members[j] == member) revert InvalidMembers(memberCount, member);
            }
            fund.members.push(member);
        }

        emit FundCreated(fundId, msg.sender, name, contribution, memberCount);
    }

    /// @notice Locks the caller's deposit; the last join automatically starts round one.
    /// @dev Joining is allowed through joinDeadline, inclusive. Requires exact USDC receipt.
    /// @param fundId ID of the forming fund whose roster includes the caller.
    function joinFund(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Forming) revert FundNotForming(fundId, fund.state);
        if (block.timestamp > fund.joinDeadline) revert JoinWindowClosed(fundId, fund.joinDeadline);
        if (!_isMember(fund, msg.sender)) revert NotMember(fundId, msg.sender);
        if (joined[fundId][msg.sender]) revert AlreadyJoined(fundId, msg.sender);

        uint256 amount = fund.depositRounds * fund.installment;
        joined[fundId][msg.sender] = true;
        deposit[fundId][msg.sender] = amount;
        fund.joinedCount += 1;
        bool startsFund = fund.joinedCount == fund.totalRounds;
        if (startsFund) {
            fund.state = FundState.Active;
            fund.currentRound = 1;
            fund.roundDeadline = block.timestamp + fund.roundDuration;
        }

        _pullExact(msg.sender, amount);
        emit Joined(fundId, msg.sender, amount);
        if (startsFund) emit FundStarted(fundId, fund.roundDeadline);
    }

    /// @notice Pays the caller's installment for the current active round.
    /// @dev Late contributions remain allowed until settlement. A complete round is
    ///      released separately by disburse, or by settleRound after its deadline.
    /// @param fundId ID of the active fund.
    function contribute(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (!joined[fundId][msg.sender]) revert NotMember(fundId, msg.sender);

        uint256 round = fund.currentRound;
        if (_paid[fundId][round][msg.sender]) revert AlreadyPaid(fundId, round, msg.sender);
        uint256 amount = fund.installment;
        _paid[fundId][round][msg.sender] = true;
        roundReceived[fundId][round] += amount;

        _pullExact(msg.sender, amount);
        emit Contributed(fundId, round, msg.sender, amount);
    }

    /// @notice Covers all unpaid installments from deposits and releases the late round.
    /// @dev Callable by anyone strictly after the deadline. Exhausted deposits cover
    ///      zero, and the recipient receives the actual, possibly short, pot.
    /// @param fundId ID of the active fund.
    function settleRound(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (block.timestamp <= fund.roundDeadline) revert RoundDeadlineNotPassed(fundId, fund.currentRound, fund.roundDeadline);

        uint256 round = fund.currentRound;
        uint256 memberCount = fund.members.length;
        for (uint256 i = 0; i < memberCount; i++) {
            address member = fund.members[i];
            if (!_paid[fundId][round][member]) {
                uint256 remaining = deposit[fundId][member];
                uint256 cover = remaining < fund.installment ? remaining : fund.installment;
                deposit[fundId][member] = remaining - cover;
                roundReceived[fundId][round] += cover;
                _paid[fundId][round][member] = true;
                emit DepositCovered(fundId, round, member, cover);
            }
        }
        _disburse(fundId, fund);
    }

    /// @notice Credits a complete round's pot to its fixed recipient and advances the fund.
    /// @dev Callable by anyone, without waiting for the deadline. Does not transfer tokens.
    /// @param fundId ID of the active fund.
    function disburse(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (!_isRoundComplete(fundId, fund)) revert RoundNotComplete(fundId, fund.currentRound);
        _disburse(fundId, fund);
    }

    /// @notice Transfers all of the caller's pending pot proceeds to the caller.
    /// @dev No-op when zero; a failed transfer reverts without losing the claim.
    function claim() external nonReentrant {
        uint256 amount = pendingClaims[msg.sender];
        if (amount == 0) return;
        pendingClaims[msg.sender] = 0;
        IERC20(usdcToken).safeTransfer(msg.sender, amount);
        emit Claimed(msg.sender, amount);
    }

    /// @notice Cancels a forming fund so joined members can withdraw their own deposits.
    /// @dev The creator may cancel anytime before start; anyone may cancel strictly
    ///      after joinDeadline. Active and completed funds cannot be cancelled.
    /// @param fundId ID of the forming fund.
    function cancelFund(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Forming) revert FundNotForming(fundId, fund.state);
        if (msg.sender != fund.creator && block.timestamp <= fund.joinDeadline) {
            revert CancellationNotAllowed(fundId, msg.sender);
        }
        fund.state = FundState.Cancelled;
        emit FundCancelled(fundId);
    }

    /// @notice Returns the caller's remaining deposit after completion or cancellation.
    /// @dev A failed transfer reverts without losing the caller's refundable balance.
    /// @param fundId ID of the completed or cancelled fund.
    function withdrawDeposit(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Completed && fund.state != FundState.Cancelled) revert FundNotOver(fundId, fund.state);
        if (!joined[fundId][msg.sender]) revert NotMember(fundId, msg.sender);
        uint256 amount = deposit[fundId][msg.sender];
        if (amount == 0) revert NothingToWithdraw(fundId, msg.sender);
        deposit[fundId][msg.sender] = 0;
        IERC20(usdcToken).safeTransfer(msg.sender, amount);
        emit DepositWithdrawn(fundId, msg.sender, amount);
    }

    /// @notice Returns a fund's rules, lifecycle state and ordered member list.
    /// @dev As in V1, an unknown ID returns a zero-initialized struct, not an existing fund.
    /// @param fundId ID to query.
    /// @return The fund data; currentRound is zero before start and stays at N on completion.
    function getFund(uint256 fundId) external view returns (Fund memory) {
        return _funds[fundId];
    }

    /// @notice Reports whether a member paid or was settled from their deposit in a round.
    /// @dev True can include zero coverage after deposit exhaustion; it does not imply a full pot.
    /// @param fundId ID to query.
    /// @param round One-based round number.
    /// @param member Member address to query.
    /// @return Whether that installment has been paid or settled.
    function hasPaid(uint256 fundId, uint256 round, address member) external view returns (bool) {
        return _paid[fundId][round][member];
    }

    /// @notice Returns a member's remaining deposit, also exposed by the deposit getter.
    /// @param fundId ID to query.
    /// @param member Member address to query.
    /// @return Remaining deposit in USDC base units.
    function depositOf(uint256 fundId, address member) external view returns (uint256) {
        return deposit[fundId][member];
    }

    /// @notice Returns the fixed deposit required for joining an existing fund.
    /// @param fundId ID to query.
    /// @return Required deposit in USDC base units.
    function requiredDeposit(uint256 fundId) external view returns (uint256) {
        Fund storage fund = _getExistingFund(fundId);
        return fund.depositRounds * fund.installment;
    }

    /// @notice Reports whether every installment in the current active round is settled.
    /// @param fundId ID to query.
    /// @return False for unknown or non-active funds, otherwise whether all members paid.
    function isRoundComplete(uint256 fundId) external view returns (bool) {
        if (fundId == 0 || fundId > totalFunds) return false;
        Fund storage fund = _funds[fundId];
        if (fund.state != FundState.Active) return false;
        return _isRoundComplete(fundId, fund);
    }

    function _getExistingFund(uint256 fundId) internal view returns (Fund storage fund) {
        if (fundId == 0 || fundId > totalFunds) revert InvalidFund(fundId);
        return _funds[fundId];
    }

    function _isMember(Fund storage fund, address account) internal view returns (bool) {
        uint256 memberCount = fund.members.length;
        for (uint256 i = 0; i < memberCount; i++) {
            if (fund.members[i] == account) return true;
        }
        return false;
    }

    function _isRoundComplete(uint256 fundId, Fund storage fund) internal view returns (bool) {
        uint256 memberCount = fund.members.length;
        uint256 round = fund.currentRound;
        for (uint256 i = 0; i < memberCount; i++) {
            if (!_paid[fundId][round][fund.members[i]]) return false;
        }
        return true;
    }

    function _disburse(uint256 fundId, Fund storage fund) internal {
        uint256 round = fund.currentRound;
        if (_disbursed[fundId][round]) revert AlreadyDisbursed(fundId, round);
        address recipient = fund.members[round - 1];
        uint256 amount = roundReceived[fundId][round];

        _disbursed[fundId][round] = true;
        roundReceived[fundId][round] = 0;
        pendingClaims[recipient] += amount;
        bool completed = round == fund.totalRounds;
        if (completed) {
            fund.state = FundState.Completed;
            fund.roundDeadline = 0;
        } else {
            fund.currentRound = round + 1;
            fund.roundDeadline = block.timestamp + fund.roundDuration;
        }

        emit Disbursed(fundId, round, recipient, amount);
        if (completed) emit FundCompleted(fundId);
    }

    // Callers record effects before this interaction and hold the reentrancy guard.
    // Any non-exact receipt reverts the entire transaction, including those effects.
    function _pullExact(address from, uint256 amount) internal {
        IERC20 token = IERC20(usdcToken);
        uint256 balanceBefore = token.balanceOf(address(this));
        token.safeTransferFrom(from, address(this), amount);
        uint256 balanceAfter = token.balanceOf(address(this));
        if (balanceAfter < balanceBefore) revert UnexpectedTransferAmount(amount, 0);
        uint256 received = balanceAfter - balanceBefore;
        if (received != amount) revert UnexpectedTransferAmount(amount, received);
    }
}
