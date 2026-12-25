// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {DuneVesting} from "../src/DuneVesting.sol";
import {Vm} from "./DuneVesting.t.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @dev Test fixture with switchable transfer behavior.
contract TestAsset is ERC20 {
    bool public shortDeposit;
    bool public refusePayment;

    constructor() ERC20("Test", "TEST") {
        _mint(msg.sender, type(uint128).max);
    }

    function configure(bool shortIn, bool refuseOut) external {
        shortDeposit = shortIn;
        refusePayment = refuseOut;
    }

    function transferFrom(address from, address to, uint256 value) public override returns (bool) {
        return super.transferFrom(from, to, shortDeposit ? value - 1 : value);
    }

    function transfer(address to, uint256 value) public override returns (bool) {
        if (refusePayment) return false;
        return super.transfer(to, value);
    }
}

contract TokenBehaviorTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant RECIPIENT = address(0xB0B);
    uint64 private constant START = 2_000_000_000;
    DuneVesting private vault;
    TestAsset private asset;

    function setUp() public {
        vm.warp(START);
        asset = new TestAsset();
        vault = new DuneVesting(asset);
        asset.approve(address(vault), type(uint128).max);
    }

    function testShortDepositRevertsEvenWithSurplus() public {
        asset.transfer(address(vault), 50);
        asset.configure(true, false);
        vm.expectRevert(DuneVesting.IncorrectDeposit.selector);
        vault.createGrant(RECIPIENT, 100, START, 0, 10);
        require(asset.balanceOf(address(vault)) == 50 && vault.grantCount() == 0);
        require(asset.allowance(address(this), address(vault)) == type(uint128).max);
    }

    function testRejectedPayoutRestoresClaim() public {
        uint256 id = vault.createGrant(RECIPIENT, 100, START, 0, 10);
        vm.warp(START + 10);
        asset.configure(false, true);
        vm.expectRevert(abi.encodeWithSelector(SafeERC20.SafeERC20FailedOperation.selector, address(asset)));
        vault.release(id);
        require(vault.getGrant(id).released == 0 && vault.releasable(id) == 100);
        require(asset.balanceOf(address(vault)) == 100);
        asset.configure(false, false);
        require(vault.release(id) == 100 && asset.balanceOf(RECIPIENT) == 100);
    }

    function testMaxAmountAndLongDuration() public {
        uint128 amount = type(uint128).max;
        uint64 duration = type(uint64).max - START - 1;
        uint256 id = vault.createGrant(RECIPIENT, amount, START, 0, duration);
        vm.warp(START + duration / 2);
        require(vault.release(id) == amount / 2);
        vm.warp(START + duration);
        vault.release(id);
        require(asset.balanceOf(RECIPIENT) == amount);
    }
}
