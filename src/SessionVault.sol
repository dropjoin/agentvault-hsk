// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title SessionVault — scoped agent payments on HSK Chain
/// @notice Port of the Aevum SessionVault design (~/workspace/aevum/project)
///         to HSK Chain for the HSK Chain Horizon Hackathon Seoul, track
///         "Agent Payments & A2A Settlement".
///
///         A human (or principal agent) opens a *session* for an agent key
///         with a per-transaction cap, a daily cap, an expiry, and a
///         recipient allowlist, then funds it with an ERC-20 settlement
///         token. The agent key can only pay allowlisted recipients within
///         the caps; the owner can revoke instantly or freeze everything.
///         Every payment emits an audit event and is bound to an unguessable
///         orderId so a payment can never be replayed or double-spent.
///
///         Rules enforced by `pay` (mirrored off-chain by the agent before signing):
///           1. session exists and is active (not revoked)
///           2. block.timestamp <= expiresAt
///           3. caller is the session's agent key
///           4. recipient is allowlisted for the session
///           5. amount > 0
///           6. amount <= perTxCap
///           7. spentToday + amount <= dailyCap (day = block.timestamp / 1 days)
///           8. amount <= session's funded balance (funded - spentTotal)
///         Owner can revoke instantly (revokeSession) or halt all spending (freeze).
///         Unspent funds of a revoked or expired session are reclaimable by the
///         owner via recoverSessionFunds, so no balance is ever stranded.
///
///         Differences vs the Aevum scaffold (which is stubs):
///         - Fully implemented here; the Aevum file is the design reference.
///         - Token is any ERC-20 (constructor arg), not hard-coded tUSD8.
///           On HSK testnet the demo token is MockUSD (6 decimals); on HSK
///           mainnet the settlement token must be a real bridged stablecoin
///           — VERIFY its address during the build, do not guess it.
///         - `Session` gains `spentTotal`, which the Aevum struct lacks but
///           rule 8 needs (funded balance = funded - spentTotal).
///         - EVM Shanghai (no Cancun opcodes), matching the Aevum constraint.
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface ISessionVault {
    struct Session {
        address agent; // session key allowed to spend
        uint256 perTxCap; // max token base units per payment
        uint256 dailyCap; // max token base units per day
        uint256 expiresAt; // unix timestamp; spending stops after this
        uint256 funded; // token base units ever funded into this session
        uint256 spentTotal; // token base units ever paid out of this session
        uint256 spentToday; // token base units spent in the current day
        uint256 spentDay; // day index (block.timestamp / 1 days) of spentToday
        bool revoked;
    }

    event SessionCreated(
        uint256 indexed sessionId,
        address indexed owner,
        address indexed agent,
        uint256 perTxCap,
        uint256 dailyCap,
        uint256 expiresAt
    );
    event SessionFunded(uint256 indexed sessionId, address indexed funder, uint256 amount);
    event SessionRevoked(uint256 indexed sessionId, address indexed owner);
    event SessionFundsRecovered(uint256 indexed sessionId, address indexed owner, uint256 amount);
    event CapsUpdated(uint256 indexed sessionId, uint256 perTxCap, uint256 dailyCap);
    event Payment(
        uint256 indexed sessionId,
        address indexed agent,
        address indexed to,
        uint256 amount,
        bytes32 orderId
    );
    event Frozen(address indexed owner);
    event Unfrozen(address indexed owner);

    error NotOwner();
    error ContractFrozen();
    error SessionNotFound();
    error SessionAlreadyRevoked();
    error SessionStillActive();
    error ERC20TransferFailed();
    error SessionExpired();
    error NotSessionAgent();
    error RecipientNotAllowlisted();
    error AmountZero();
    error ExceedsPerTxCap();
    error ExceedsDailyCap();
    error InsufficientSessionBalance();
    error OrderAlreadyPaid();
    error BadAgent();
    error BadExpiry();
}

/// @notice Scoped session-key payment vault. Owner funds sessions; agent keys
///         spend within caps; anyone can verify the audit trail on-chain.
contract SessionVault is ISessionVault {
    IERC20 public immutable TOKEN;
    address public owner;
    bool public frozen;

    uint256 public nextSessionId;
    mapping(uint256 => Session) public sessions;
    // sessionId => recipient => allowlisted
    mapping(uint256 => mapping(address => bool)) public recipientAllowed;
    // keccak256(agent, orderId) => paid, so an order can't be paid twice
    // and a payment authorisation can't be replayed for a different order.
    mapping(bytes32 => bool) public orderPaid;

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier notFrozen() {
        if (frozen) revert ContractFrozen();
        _;
    }

    constructor(address _token) {
        TOKEN = IERC20(_token);
        owner = msg.sender;
    }

    /// @notice Open a scoped session for an agent key. Owner only.
    function createSession(
        address agent,
        uint256 perTxCap,
        uint256 dailyCap,
        uint256 expiresAt,
        address[] calldata recipients
    ) external onlyOwner notFrozen returns (uint256 sessionId) {
        if (agent == address(0)) revert BadAgent();
        if (expiresAt <= block.timestamp) revert BadExpiry();
        sessionId = nextSessionId++;
        sessions[sessionId] = Session({
            agent: agent,
            perTxCap: perTxCap,
            dailyCap: dailyCap,
            expiresAt: expiresAt,
            funded: 0,
            spentTotal: 0,
            spentToday: 0,
            spentDay: block.timestamp / 1 days,
            revoked: false
        });
        for (uint256 i = 0; i < recipients.length; i++) {
            recipientAllowed[sessionId][recipients[i]] = true;
        }
        emit SessionCreated(sessionId, msg.sender, agent, perTxCap, dailyCap, expiresAt);
    }

    /// @notice Fund a session with the settlement token. Owner only; owner
    ///         must approve this contract first (transferFrom pulls funds).
    function fundSession(uint256 sessionId, uint256 amount) external onlyOwner notFrozen {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) revert SessionNotFound();
        if (s.revoked) revert SessionAlreadyRevoked();
        // Checks-effects-interactions: credit the session before pulling
        // funds, matching the Aevum port (was transfer-then-credit).
        s.funded += amount;
        if (!TOKEN.transferFrom(msg.sender, address(this), amount)) revert InsufficientSessionBalance();
        emit SessionFunded(sessionId, msg.sender, amount);
    }

    /// @notice Pay an invoice from a session. Caller must be the session agent.
    ///         Enforces all 8 rules listed in the interface NatSpec.
    function pay(uint256 sessionId, address to, uint256 amount, bytes32 orderId)
        external
        notFrozen
    {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) revert SessionNotFound();
        if (s.revoked) revert SessionAlreadyRevoked();
        if (block.timestamp > s.expiresAt) revert SessionExpired();
        if (msg.sender != s.agent) revert NotSessionAgent();
        if (!recipientAllowed[sessionId][to]) revert RecipientNotAllowlisted();
        if (amount == 0) revert AmountZero();
        if (amount > s.perTxCap) revert ExceedsPerTxCap();
        uint256 today = block.timestamp / 1 days;
        uint256 spentToday = s.spentDay == today ? s.spentToday : 0;
        if (spentToday + amount > s.dailyCap) revert ExceedsDailyCap();
        if (amount > s.funded - s.spentTotal) revert InsufficientSessionBalance();
        bytes32 key = keccak256(abi.encodePacked(msg.sender, orderId));
        if (orderPaid[key]) revert OrderAlreadyPaid();
        orderPaid[key] = true;
        // Checks-effects-interactions: state first, token transfer last.
        s.spentTotal += amount;
        s.spentToday = spentToday + amount;
        s.spentDay = today;
        if (!TOKEN.transfer(to, amount)) revert InsufficientSessionBalance();
        emit Payment(sessionId, msg.sender, to, amount, orderId);
    }

    /// @notice Instant revocation. Owner only. Spending stops immediately.
    function revokeSession(uint256 sessionId) external onlyOwner {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) revert SessionNotFound();
        if (s.revoked) revert SessionAlreadyRevoked();
        s.revoked = true;
        emit SessionRevoked(sessionId, msg.sender);
    }

    /// @notice Reclaim the unspent balance of a session that can no longer
    ///         spend: revoked, or past expiry. Owner only. Without this,
    ///         funds funded into a revoked or expired session would sit
    ///         locked in the vault forever. A live session reverts, so the
    ///         owner cannot pull funds out from under a working agent.
    ///         Balance is funded - spentTotal, so recovery sets spentTotal
    ///         to funded; the event records the recovery distinctly from
    ///         payments. Checks-effects-interactions: state first, transfer last.
    function recoverSessionFunds(uint256 sessionId) external onlyOwner {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) revert SessionNotFound();
        if (!s.revoked && block.timestamp <= s.expiresAt) revert SessionStillActive();
        uint256 remaining = s.funded - s.spentTotal;
        if (remaining == 0) revert AmountZero();
        s.spentTotal = s.funded;
        if (!TOKEN.transfer(msg.sender, remaining)) revert ERC20TransferFailed();
        emit SessionFundsRecovered(sessionId, msg.sender, remaining);
    }

    /// @notice Adjust caps of a live session. Owner only.
    function setCaps(uint256 sessionId, uint256 perTxCap, uint256 dailyCap)
        external
        onlyOwner
        notFrozen
    {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) revert SessionNotFound();
        if (s.revoked) revert SessionAlreadyRevoked();
        s.perTxCap = perTxCap;
        s.dailyCap = dailyCap;
        emit CapsUpdated(sessionId, perTxCap, dailyCap);
    }

    /// @notice Halt all session spending. Owner only.
    function freeze() external onlyOwner {
        frozen = true;
        emit Frozen(msg.sender);
    }

    /// @notice Resume spending after a freeze. Owner only.
    function unfreeze() external onlyOwner {
        frozen = false;
        emit Unfrozen(msg.sender);
    }

    /// @notice Read-only usability check mirroring the pay() rules.
    function isSessionUsable(uint256 sessionId) external view returns (bool) {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) return false;
        if (s.revoked) return false;
        if (frozen) return false;
        if (block.timestamp > s.expiresAt) return false;
        return true;
    }

    /// @notice Settlement token still spendable in this session today.
    function remainingTodayOf(uint256 sessionId) external view returns (uint256) {
        Session storage s = sessions[sessionId];
        if (s.agent == address(0)) return 0;
        uint256 today = block.timestamp / 1 days;
        uint256 spentToday = s.spentDay == today ? s.spentToday : 0;
        if (spentToday >= s.dailyCap) return 0;
        return s.dailyCap - spentToday;
    }

    /// @notice Funded balance left in a session (funded - spentTotal).
    function sessionBalanceOf(uint256 sessionId) external view returns (uint256) {
        Session storage s = sessions[sessionId];
        return s.funded - s.spentTotal;
    }
}
