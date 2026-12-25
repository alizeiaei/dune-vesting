// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @notice Fully funded, irrevocable grants for one standard, non-rebasing ERC-20.
/// @dev Anyone can fund a grant or trigger a payout. The recipient cannot be changed.
contract DuneVesting is ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Grant {
        address beneficiary;
        uint64 start;
        uint64 cliff;
        uint64 end;
        uint128 amount;
        uint128 released;
    }

    IERC20 public immutable token;
    uint256 public grantCount;
    mapping(uint256 id => Grant) private _grants;

    error InvalidToken();
    error InvalidBeneficiary();
    error ZeroAmount();
    error InvalidSchedule();
    error IncorrectDeposit();
    error UnknownGrant(uint256 id);
    error NothingToRelease(uint256 id);

    event GrantCreated(
        uint256 indexed id,
        address indexed funder,
        address indexed beneficiary,
        uint128 amount,
        uint64 start,
        uint64 cliff,
        uint64 end
    );
    event Released(uint256 indexed id, address indexed beneficiary, uint128 amount);

    constructor(IERC20 asset) {
        if (address(asset).code.length == 0) revert InvalidToken();
        token = asset;
    }

    /// @param amount Token base units. Approve this contract for the amount before calling.
    /// @param start Unix timestamp in seconds. Use zero to start in the current block.
    /// @param cliffDuration Seconds from start until the first permitted payout.
    /// @param duration Total seconds from start to full vesting, including the cliff.
    function createGrant(address beneficiary, uint128 amount, uint64 start, uint64 cliffDuration, uint64 duration)
        external
        nonReentrant
        returns (uint256 id)
    {
        if (beneficiary == address(0) || beneficiary == address(this)) revert InvalidBeneficiary();
        if (amount == 0) revert ZeroAmount();
        uint64 nowSeconds = SafeCast.toUint64(block.timestamp);
        if (start == 0) start = nowSeconds;
        if (start < nowSeconds || duration == 0 || cliffDuration > duration || start > type(uint64).max - duration) {
            revert InvalidSchedule();
        }

        // Record a grant only after its full deposit arrives. Donations never count as funding.
        uint256 beforeBalance = token.balanceOf(address(this));
        token.safeTransferFrom(msg.sender, address(this), amount);
        uint256 afterBalance = token.balanceOf(address(this));
        if (afterBalance < beforeBalance || afterBalance - beforeBalance != amount) revert IncorrectDeposit();

        uint64 cliff = start + cliffDuration;
        uint64 end = start + duration;
        id = ++grantCount;
        _grants[id] = Grant(beneficiary, start, cliff, end, amount, 0);
        emit GrantCreated(id, msg.sender, beneficiary, amount, start, cliff, end);
    }

    function getGrant(uint256 id) external view returns (Grant memory) {
        return _grant(id);
    }

    /// @notice Cumulative entitlement at a given timestamp, including tokens already paid.
    function vestedAt(uint256 id, uint256 timestamp) public view returns (uint128) {
        Grant storage grant = _grant(id);
        if (timestamp < grant.cliff) return 0;
        if (timestamp >= grant.end) return grant.amount;

        // Elapsed is below 2^64 and the amount below 2^128. The product fits in uint256.
        uint256 elapsed = timestamp - grant.start;
        return SafeCast.toUint128(uint256(grant.amount) * elapsed / (grant.end - grant.start));
    }

    function releasable(uint256 id) public view returns (uint128) {
        return vestedAt(id, block.timestamp) - _grants[id].released;
    }

    /// @notice Pays the beneficiary even if another account calls this function.
    function release(uint256 id) external nonReentrant returns (uint128 due) {
        due = releasable(id);
        if (due == 0) revert NothingToRelease(id);
        Grant storage grant = _grants[id];
        grant.released += due;
        token.safeTransfer(grant.beneficiary, due);
        emit Released(id, grant.beneficiary, due);
    }

    function _grant(uint256 id) private view returns (Grant storage grant) {
        grant = _grants[id];
        if (grant.beneficiary == address(0)) revert UnknownGrant(id);
    }
}
