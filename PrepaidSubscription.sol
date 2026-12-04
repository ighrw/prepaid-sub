// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PrepaidSubscription
/// @notice Prepaid subscription plans billed in fixed blocks of time.
/// @dev A plan is a price plus a period length. Subscribers pay upfront for
///      one or more periods and the contract stores an absolute expiry, so
///      reads are a single storage lookup and no renewal keeper is needed.
contract PrepaidSubscription {
    /// @notice A purchasable subscription plan.
    /// @param pricePerPeriod Cost of one billing period, in wei.
    /// @param periodSeconds Length of one billing period, in seconds.
    /// @param enabled Whether new purchases are currently allowed.
    struct Plan {
        uint256 pricePerPeriod;
        uint256 periodSeconds;
        bool enabled;
    }

    /// @notice The subscription a single address currently holds.
    /// @param planId Plan that was bought most recently.
    /// @param expiresAt Unix timestamp at which access stops.
    struct Subscription {
        uint256 planId;
        uint256 expiresAt;
    }

    /// @notice Shortest accepted billing period.
    uint256 public constant MIN_PERIOD = 1 hours;
    /// @notice Longest accepted billing period.
    uint256 public constant MAX_PERIOD = 365 days;
    /// @notice Largest number of periods that can be prepaid in one call.
    uint256 public constant MAX_PERIODS = 24;

    /// @notice Account allowed to manage plans and move revenue.
    address public admin;
    /// @notice Number of plans registered so far; plan ids start at 1.
    uint256 public planCount;
    /// @notice Total value accepted through subscribe.
    uint256 public totalDeposited;
    /// @notice Total value paid out through withdraw.
    uint256 public totalWithdrawn;

    mapping(uint256 => Plan) private _plans;
    mapping(address => Subscription) private _subscriptions;

    /// @notice Emitted when a plan is registered.
    event PlanCreated(uint256 indexed planId, uint256 pricePerPeriod, uint256 periodSeconds);
    /// @notice Emitted when a plan price or period is changed.
    event PlanUpdated(uint256 indexed planId, uint256 pricePerPeriod, uint256 periodSeconds);
    /// @notice Emitted when a plan is switched on or off.
    event PlanEnabled(uint256 indexed planId, bool enabled);
    /// @notice Emitted on every successful purchase.
    event Subscribed(
        address indexed subscriber,
        uint256 indexed planId,
        uint256 periods,
        uint256 expiresAt,
        uint256 paid
    );
    /// @notice Emitted when revenue leaves the contract.
    event Withdrawn(address indexed to, uint256 amount);
    /// @notice Emitted when admin rights move to a new account.
    event AdminTransferred(address indexed previousAdmin, address indexed newAdmin);

    error NotAdmin(address caller);
    error ZeroAddress();
    error UnknownPlan(uint256 planId);
    error PlanDisabled(uint256 planId);
    error ZeroPeriods();
    error TooManyPeriods(uint256 periods);
    error PeriodOutOfRange(uint256 periodSeconds);
    error ZeroPrice();
    error WrongPayment(uint256 expected, uint256 received);
    error NothingToWithdraw();
    error TransferFailed(address to, uint256 amount);

    /// @notice Restricts a function to the current admin.
    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin(msg.sender);
        _;
    }

    constructor() {
        admin = msg.sender;
        emit AdminTransferred(address(0), msg.sender);
    }

    /// @notice Register a new plan.
    /// @param pricePerPeriod Cost of one period in wei; must be above zero.
    /// @param periodSeconds Length of one period; bounded by MIN_PERIOD and MAX_PERIOD.
    /// @return planId Identifier of the new plan.
    function createPlan(uint256 pricePerPeriod, uint256 periodSeconds)
        external
        onlyAdmin
        returns (uint256 planId)
    {
        _checkPlan(pricePerPeriod, periodSeconds);
        planId = ++planCount;
        _plans[planId] = Plan({
            pricePerPeriod: pricePerPeriod,
            periodSeconds: periodSeconds,
            enabled: true
        });
        emit PlanCreated(planId, pricePerPeriod, periodSeconds);
    }

    /// @notice Change the price or period of an existing plan.
    /// @dev Live subscriptions keep the expiry they already paid for.
    function setPlan(uint256 planId, uint256 pricePerPeriod, uint256 periodSeconds) external onlyAdmin {
        Plan storage plan = _plan(planId);
        _checkPlan(pricePerPeriod, periodSeconds);
        plan.pricePerPeriod = pricePerPeriod;
        plan.periodSeconds = periodSeconds;
        emit PlanUpdated(planId, pricePerPeriod, periodSeconds);
    }

    /// @notice Switch a plan on or off. Existing subscriptions keep running.
    function setPlanEnabled(uint256 planId, bool enabled) external onlyAdmin {
        Plan storage plan = _plan(planId);
        plan.enabled = enabled;
        emit PlanEnabled(planId, enabled);
    }

    /// @notice Prepay one or more periods of a plan.
    /// @dev Payment must match quote(planId, periods) exactly.
    /// @return expiresAt Expiry after the purchase is applied.
    function subscribe(uint256 planId, uint256 periods) external payable returns (uint256 expiresAt) {
        Plan storage plan = _plan(planId);
        if (!plan.enabled) revert PlanDisabled(planId);
        if (periods == 0) revert ZeroPeriods();
        if (periods > MAX_PERIODS) revert TooManyPeriods(periods);

        uint256 expected = plan.pricePerPeriod * periods;
        if (msg.value != expected) revert WrongPayment(expected, msg.value);

        uint256 start = _subscriptions[msg.sender].expiresAt;
        if (start < block.timestamp) {
            start = block.timestamp;
        }
        expiresAt = start + periods * plan.periodSeconds;
        _subscriptions[msg.sender] = Subscription({planId: planId, expiresAt: expiresAt});
        totalDeposited += msg.value;
        emit Subscribed(msg.sender, planId, periods, expiresAt, msg.value);
    }

    /// @notice Whether an address currently has a running subscription.
    function active(address who) public view returns (bool) {
        return _subscriptions[who].expiresAt > block.timestamp;
    }

    /// @notice Seconds left on a subscription, zero once it has lapsed.
    function remainingTime(address who) public view returns (uint256) {
        uint256 expiry = _subscriptions[who].expiresAt;
        if (expiry <= block.timestamp) {
            return 0;
        }
        return expiry - block.timestamp;
    }

    /// @notice Expiry timestamp for an address, in the past when inactive.
    function expiresAt(address who) external view returns (uint256) {
        return _subscriptions[who].expiresAt;
    }

    /// @notice Plan that an address last bought from.
    function planOf(address who) external view returns (uint256) {
        return _subscriptions[who].planId;
    }

    /// @notice Exact payment required for a purchase.
    function quote(uint256 planId, uint256 periods) external view returns (uint256) {
        Plan storage plan = _plan(planId);
        return plan.pricePerPeriod * periods;
    }

    /// @notice Read a plan in one call.
    function getPlan(uint256 planId)
        external
        view
        returns (uint256 pricePerPeriod, uint256 periodSeconds, bool enabled)
    {
        Plan storage plan = _plan(planId);
        return (plan.pricePerPeriod, plan.periodSeconds, plan.enabled);
    }

    /// @notice Batch helper so callers do not loop over `active` themselves.
    /// @param who Addresses to check, in the same order as the results.
    function batchActive(address[] calldata who) external view returns (bool[] memory results) {
        results = new bool[](who.length);
        for (uint256 i = 0; i < who.length; i++) {
            results[i] = _subscriptions[who[i]].expiresAt > block.timestamp;
        }
    }

    /// @notice Move collected revenue to an address chosen by the admin.
    function withdraw(address payable to, uint256 amount) external onlyAdmin {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0 || amount > address(this).balance) revert NothingToWithdraw();
        totalWithdrawn += amount;
        (bool ok, ) = to.call{value: amount}("");
        if (!ok) revert TransferFailed(to, amount);
        emit Withdrawn(to, amount);
    }

    /// @notice Hand admin rights to another account.
    function transferAdmin(address newAdmin) external onlyAdmin {
        if (newAdmin == address(0)) revert ZeroAddress();
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }

    /// @dev Shared bounds check for plan creation and updates.
    function _checkPlan(uint256 pricePerPeriod, uint256 periodSeconds) private pure {
        if (pricePerPeriod == 0) revert ZeroPrice();
        if (periodSeconds < MIN_PERIOD || periodSeconds > MAX_PERIOD) revert PeriodOutOfRange(periodSeconds);
    }

    /// @dev Load a plan or revert when the id was never registered.
    function _plan(uint256 planId) private view returns (Plan storage) {
        if (planId == 0 || planId > planCount) revert UnknownPlan(planId);
        return _plans[planId];
    }
}
