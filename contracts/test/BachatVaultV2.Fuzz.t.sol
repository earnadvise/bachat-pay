// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BachatVaultV2} from "../BachatVaultV2.sol";
import {BachatVaultV2TestBase} from "./BachatVaultV2.Base.t.sol";

contract BachatVaultV2FuzzTest is BachatVaultV2TestBase {
    /// Early withdrawal: fee = amount*2/100 (floor), payout + fee == balance, tokens move exactly.
    function testFuzz_EarlyFeeIsTwoPercentAndConserves(uint256 amount) public {
        amount = bound(amount, 1, INITIAL);
        uint256 id = _create(alice, 0, block.timestamp + 7 days);
        _deposit(alice, id, amount);

        uint256 expectedFee = (amount * 2) / 100;
        (uint256 payout, uint256 fee, bool early) = vault.previewWithdraw(id);
        assertTrue(early);
        assertEq(fee, expectedFee);
        assertEq(payout + fee, amount, "payout + fee == balance");

        uint256 aliceBefore = usdc.balanceOf(alice);
        _withdraw(alice, id);
        assertEq(usdc.balanceOf(alice) - aliceBefore, payout);
        assertEq(vault.accruedFees(), expectedFee);
        assertEq(usdc.balanceOf(address(vault)), expectedFee);

        vm.prank(feeRecipient);
        if (expectedFee == 0) {
            vm.expectRevert();
            vault.claimFees();
        } else {
            vault.claimFees();
            assertEq(usdc.balanceOf(feeRecipient), expectedFee);
            assertEq(usdc.balanceOf(address(vault)), 0);
        }
    }

    /// Whatever the config, behaviour matches an independent model of the early-withdrawal rule,
    /// and previewWithdraw predicts the actual payout and fee.
    function testFuzz_FeeRuleMatchesSpecAndPreview(
        uint256 amount,
        uint256 target,
        uint256 unlockOffset,
        uint256 warpBy
    ) public {
        amount = bound(amount, 1, 1e10);
        target = bound(target, 0, 2e10);
        unlockOffset = bound(unlockOffset, 0, 60 days);
        warpBy = bound(warpBy, 0, 90 days);
        uint256 unlock = unlockOffset == 0 ? 0 : block.timestamp + unlockOffset;
        uint256 id = _create(alice, target, unlock);
        _deposit(alice, id, amount);
        vm.warp(block.timestamp + warpBy);

        bool early;
        if (unlock != 0) early = block.timestamp < unlock;
        else early = target != 0 && amount < target;
        uint256 expectedFee = early ? (amount * 2) / 100 : 0;

        (uint256 pPayout, uint256 pFee, bool pEarly) = vault.previewWithdraw(id);
        assertEq(pEarly, early);
        assertEq(pFee, expectedFee);
        assertEq(pPayout, amount - expectedFee);

        uint256 before_ = usdc.balanceOf(alice);
        _withdraw(alice, id);
        assertEq(usdc.balanceOf(alice) - before_, pPayout, "preview == actual payout");
        assertEq(vault.accruedFees(), pFee, "preview == actual fee");
    }

    /// S3: at or after the unlock date there is never a fee, regardless of target/balance.
    function testFuzz_NoFeeAtOrAfterUnlock(uint256 amount, uint256 target, uint256 unlockOffset, uint256 extra) public {
        amount = bound(amount, 1, 1e10);
        target = bound(target, 0, type(uint128).max);
        unlockOffset = bound(unlockOffset, 1, 365 days);
        extra = bound(extra, 0, 365 days);
        uint256 unlock = block.timestamp + unlockOffset;
        uint256 id = _create(alice, target, unlock);
        _deposit(alice, id, amount);
        vm.warp(unlock + extra);
        _withdraw(alice, id);
        assertEq(vault.accruedFees(), 0);
        assertEq(usdc.balanceOf(alice), INITIAL);
    }

    /// No date: fee iff 0 < target and balance < target.
    function testFuzz_NoDateFeeOnlyWhileTargetUnmet(uint256 amount, uint256 target) public {
        amount = bound(amount, 1, 1e10);
        target = bound(target, 0, 2e10);
        uint256 id = _create(alice, target, 0);
        _deposit(alice, id, amount);
        _withdraw(alice, id);
        bool early = target != 0 && amount < target;
        assertEq(vault.accruedFees(), early ? (amount * 2) / 100 : 0);
    }

    /// Several depositors (gifts included) accumulate exactly into the vault balance.
    function testFuzz_DepositsAccumulateExactly(uint256 a1, uint256 a2, uint256 a3) public {
        a1 = bound(a1, 1, 1e11);
        a2 = bound(a2, 1, 1e11);
        a3 = bound(a3, 1, 1e11);
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, a1);
        _deposit(bob, id, a2);
        _deposit(carol, id, a3);
        assertEq(vault.getVault(id).balance, a1 + a2 + a3);
        assertEq(usdc.balanceOf(address(vault)), a1 + a2 + a3);
        _withdraw(alice, id);
        assertEq(usdc.balanceOf(alice), INITIAL - a1 + a1 + a2 + a3);
    }

    function testFuzz_OnlyOwnerCanWithdraw(address caller) public {
        vm.assume(caller != alice);
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NotOwner.selector, id, caller, alice));
        vm.prank(caller);
        vault.withdraw(id);
    }

    function testFuzz_OnlyFeeRecipientClaims(address caller) public {
        vm.assume(caller != feeRecipient);
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NotFeeRecipient.selector, caller, feeRecipient));
        vm.prank(caller);
        vault.claimFees();
    }

    function testFuzz_InvalidIdsAlwaysRevert(uint256 id) public {
        _create(alice, 0, 0);
        _create(bob, 0, 0);
        id = bound(id, 3, type(uint256).max);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, id));
        vault.previewWithdraw(id);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, id));
        _deposit(alice, id, 1);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, id));
        _withdraw(alice, id);
    }
}
