// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {DuneVesting} from "../src/DuneVesting.sol";
import {DuneToken} from "./fixtures/DuneToken.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

interface Vm {
    function warp(uint256 time) external;
    function prank(address sender) external;
    function expectRevert(bytes4 reason) external;
    function expectRevert(bytes calldata reason) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, address emitter) external;
}

abstract contract Setup {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint64 internal constant START = 2_000_000_000;
    uint64 internal constant TERM = 360 days;
    uint64 internal constant CLIFF = 90 days;
    uint128 internal constant AMOUNT = 12_000e18;
    address internal constant ALI = address(0xA11);
    address internal constant BOB = address(0xB0B);
    DuneToken internal token;
    DuneVesting internal vault;

    function setUp() public {
        vm.warp(START - 1 days);
        token = new DuneToken(address(this));
        vault = new DuneVesting(token);
        token.approve(address(vault), AMOUNT);
    }

    function create() internal returns (uint256) {
        return vault.createGrant(ALI, AMOUNT, START, CLIFF, TERM);
    }
}

contract ScheduleTest is Setup {
    event log_named_uint(string key, uint256 val);

    function testDemo() public {
        uint256 id = create();
        vm.warp(START + CLIFF - 1);
        require(vault.releasable(id) == 0);
        emit log_named_uint("Before cliff, available DUNE", vault.releasable(id) / 1e18);
        vm.warp(START + CLIFF);
        uint128 first = vault.release(id);
        require(first == 3_000e18);
        emit log_named_uint("Day 90, new payout in DUNE", first / 1e18);
        vm.warp(START + 180 days);
        require(vault.vestedAt(id, START + 180 days) == 6_000e18);
        uint128 second = vault.release(id);
        require(second == 3_000e18);
        emit log_named_uint("Day 180, new payout in DUNE", second / 1e18);
        vm.warp(START + TERM);
        uint128 last = vault.release(id);
        require(last == 6_000e18);
        emit log_named_uint("Day 360, new payout in DUNE", last / 1e18);
        require(token.balanceOf(ALI) == AMOUNT && token.balanceOf(address(vault)) == 0);
        emit log_named_uint("Final DUNE balance", token.balanceOf(ALI) / 1e18);
    }

    function testGrantFundedAndLogged() public {
        vm.expectEmit(true, true, true, true, address(vault));
        emit DuneVesting.GrantCreated(1, address(this), ALI, AMOUNT, START, START + CLIFF, START + TERM);
        uint256 id = create();
        DuneVesting.Grant memory g = vault.getGrant(id);
        require(id == 1 && g.amount == AMOUNT && g.released == 0 && g.beneficiary == ALI);
        require(token.balanceOf(address(vault)) == AMOUNT);
        require(token.allowance(address(this), address(vault)) == 0);
    }

    function testBeforeStartAndBeforeCliff() public {
        uint256 id = create();
        require(vault.releasable(id) == 0);
        vm.warp(START + CLIFF - 1);
        vm.expectRevert(abi.encodeWithSelector(DuneVesting.NothingToRelease.selector, id));
        vault.release(id);
    }

    function testAnyoneCanTriggerButOnlyBeneficiaryGetsPaid() public {
        uint256 id = create();
        vm.warp(START + 180 days);
        vm.expectEmit(true, true, false, true, address(vault));
        emit DuneVesting.Released(id, ALI, 6_000e18);
        vm.prank(BOB);
        vault.release(id);
        require(token.balanceOf(BOB) == 0 && token.balanceOf(ALI) == 6_000e18);
    }

    function testRepeatedReleaseRejected() public {
        uint256 id = create();
        vm.warp(START + TERM);
        vault.release(id);
        vm.warp(START + TERM + 10 days);
        vm.expectRevert(abi.encodeWithSelector(DuneVesting.NothingToRelease.selector, id));
        vault.release(id);
        require(vault.releasable(id) == 0);
    }

    function testDurationEqualsCliff() public {
        uint256 id = vault.createGrant(ALI, AMOUNT, START, TERM, TERM);
        require(vault.vestedAt(id, START + TERM - 1) == 0);
        require(vault.vestedAt(id, START + TERM) == AMOUNT);
    }

    function testImmediateStartNoCliffAndRounding() public {
        uint256 id = vault.createGrant(ALI, 10, 0, 0, 3);
        uint64 start = vault.getGrant(id).start;
        require(start == START - 1 days && vault.releasable(id) == 0);
        vm.warp(start + 1);
        require(vault.release(id) == 3);
        vm.warp(start + 2);
        require(vault.release(id) == 3);
        vm.warp(start + 3);
        require(vault.release(id) == 4);
        require(token.balanceOf(ALI) == 10);
    }

    function testIndependentGrantsAndDirectDonation() public {
        uint256 a = create();
        token.transfer(BOB, 501e18);
        vm.prank(BOB);
        token.approve(address(vault), 500e18);
        vm.prank(BOB);
        uint256 b = vault.createGrant(BOB, 500e18, START, 0, 180 days);
        token.transfer(address(vault), 1e18);
        vm.warp(START + 180 days);
        require(vault.release(b) == 500e18);
        require(vault.releasable(a) == 6_000e18);
        vm.warp(START + TERM);
        require(vault.release(a) == AMOUNT);
        require(token.balanceOf(address(vault)) == 1e18 && vault.grantCount() == 2);
    }

    function testFuzzTwoClaimsConserveGrant(uint64 offset, uint128 seed) public {
        uint128 amount = 1 + seed % AMOUNT;
        uint256 id = vault.createGrant(ALI, amount, START, CLIFF, TERM);
        uint64 t = offset % (TERM + 1);
        vm.warp(START + t);
        uint256 expected = t < CLIFF ? 0 : uint256(amount) * t / TERM;
        require(vault.releasable(id) == expected);
        if (expected > 0) vault.release(id);
        require(vault.releasable(id) == 0);
        require(token.balanceOf(ALI) + token.balanceOf(address(vault)) == amount);
        vm.warp(START + TERM);
        if (expected < amount) vault.release(id);
        require(token.balanceOf(ALI) == amount && token.balanceOf(address(vault)) == 0);
        require(vault.getGrant(id).released == amount);
    }

    function testFuzzVestingNeverDecreases(uint64 left, uint64 right) public {
        uint256 id = create();
        uint64 a = left % (TERM + 2);
        uint64 b = right % (TERM + 2);
        if (a > b) (a, b) = (b, a);
        uint128 earlier = vault.vestedAt(id, START + a);
        uint128 later = vault.vestedAt(id, START + b);
        require(earlier <= later && later <= AMOUNT);
    }
}

contract ValidationTest is Setup {
    function testNoTokenCode() public {
        vm.expectRevert(DuneVesting.InvalidToken.selector);
        new DuneVesting(IERC20(BOB));
    }

    function testBadRecipients() public {
        vm.expectRevert(DuneVesting.InvalidBeneficiary.selector);
        vault.createGrant(address(0), AMOUNT, START, CLIFF, TERM);
        vm.expectRevert(DuneVesting.InvalidBeneficiary.selector);
        vault.createGrant(address(vault), AMOUNT, START, CLIFF, TERM);
    }

    function testZeroAmount() public {
        vm.expectRevert(DuneVesting.ZeroAmount.selector);
        vault.createGrant(ALI, 0, START, CLIFF, TERM);
    }

    function testBadSchedule() public {
        vm.expectRevert(DuneVesting.InvalidSchedule.selector);
        vault.createGrant(ALI, AMOUNT, START - 2 days, CLIFF, TERM);
        vm.expectRevert(DuneVesting.InvalidSchedule.selector);
        vault.createGrant(ALI, AMOUNT, START, 0, 0);
        vm.expectRevert(DuneVesting.InvalidSchedule.selector);
        vault.createGrant(ALI, AMOUNT, START, TERM + 1, TERM);
        vm.expectRevert(DuneVesting.InvalidSchedule.selector);
        vault.createGrant(ALI, AMOUNT, type(uint64).max, 0, 1);
        require(token.balanceOf(address(vault)) == 0);
    }

    function testMissingApprovalDoesNotCreateGrant() public {
        token.approve(address(vault), 0);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(vault), 0, AMOUNT)
        );
        create();
        require(vault.grantCount() == 0 && token.balanceOf(address(vault)) == 0);
    }

    function testUnknownGrant() public {
        vm.expectRevert(abi.encodeWithSelector(DuneVesting.UnknownGrant.selector, 0));
        vault.getGrant(0);
        vm.expectRevert(abi.encodeWithSelector(DuneVesting.UnknownGrant.selector, 42));
        vault.release(42);
    }
}
