// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {BachatVaultV2} from "../BachatVaultV2.sol";
import {BachatVaultV2TestBase} from "./BachatVaultV2.Base.t.sol";

contract BachatVaultV2UnitTest is BachatVaultV2TestBase {
    // ───────────── constructor ─────────────

    function test_Constructor_SetsImmutables() public view {
        assertEq(address(vault.usdc()), address(usdc));
        assertEq(vault.feeRecipient(), feeRecipient);
        assertEq(vault.FEE_BPS(), 200);
        assertEq(vault.totalVaults(), 0);
        assertEq(vault.accruedFees(), 0);
    }

    function test_RevertConstructor_ZeroToken() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.ZeroAddress.selector, address(0), feeRecipient));
        new BachatVaultV2(address(0), feeRecipient);
    }

    function test_RevertConstructor_ZeroFeeRecipient() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.ZeroAddress.selector, address(usdc), address(0)));
        new BachatVaultV2(address(usdc), address(0));
    }

    function test_RevertConstructor_TokenWithoutCode() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidToken.selector, alice));
        new BachatVaultV2(alice, feeRecipient);
    }

    // ───────────── createVault ─────────────

    function test_CreateVault_StoresFieldsAndEmits() public {
        vm.expectEmit(true, true, false, true, address(vault));
        emit BachatVaultV2.VaultCreated(1, alice, "Laptop", 500e6, 123456);
        vm.prank(alice);
        uint256 id = vault.createVault("Laptop", 500e6, 123456);

        assertEq(id, 1);
        assertEq(vault.totalVaults(), 1);
        BachatVaultV2.Vault memory v = vault.getVault(id);
        assertEq(v.owner, alice);
        assertEq(v.goalName, "Laptop");
        assertEq(v.targetAmount, 500e6);
        assertEq(v.unlockTime, 123456);
        assertEq(v.balance, 0);
        assertFalse(v.withdrawn);
        assertEq(usdc.balanceOf(address(vault)), 0, "creation moves no tokens");
    }

    function test_CreateVault_TracksUserVaultsInOrder() public {
        _create(alice, 0, 0);
        _create(bob, 0, 0);
        _create(alice, 0, 0);
        uint256[] memory ids = vault.getUserVaults(alice);
        assertEq(ids.length, 2);
        assertEq(ids[0], 1);
        assertEq(ids[1], 3);
        assertEq(vault.getUserVaults(bob).length, 1);
        assertEq(vault.getUserVaults(carol).length, 0);
    }

    function test_CreateVault_EmptyNameAllowed() public {
        vm.prank(alice);
        uint256 id = vault.createVault("", 0, 0);
        assertEq(vault.getVault(id).goalName, "");
    }

    function test_GetVault_UnknownIdReturnsDefaults() public view {
        BachatVaultV2.Vault memory v = vault.getVault(42);
        assertEq(v.owner, address(0));
        assertEq(v.balance, 0);
    }

    // ───────────── deposit ─────────────

    function test_Deposit_CreditsVaultAndEmits() public {
        uint256 id = _create(alice, 0, 0);
        vm.expectEmit(true, false, false, true, address(vault));
        emit BachatVaultV2.Deposited(id, AMOUNT);
        _deposit(alice, id, AMOUNT);

        assertEq(vault.getVault(id).balance, AMOUNT);
        assertEq(usdc.balanceOf(address(vault)), AMOUNT);
        assertEq(usdc.balanceOf(alice), INITIAL - AMOUNT);
    }

    function test_Deposit_AccumulatesAndAnyoneCanGift() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        _deposit(bob, id, 500e6);
        assertEq(vault.getVault(id).balance, AMOUNT + 500e6);
        assertEq(vault.getVault(id).owner, alice);
    }

    function test_RevertDeposit_ZeroAmount() public {
        uint256 id = _create(alice, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.ZeroAmount.selector, id, 0));
        _deposit(alice, id, 0);
    }

    function test_RevertDeposit_InvalidVaultIds() public {
        _create(alice, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 0));
        _deposit(alice, 0, 1);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 2));
        _deposit(alice, 2, 1);
    }

    function test_RevertDeposit_InvalidIdCheckedBeforeZeroAmount() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 9));
        _deposit(alice, 9, 0);
    }

    function test_RevertDeposit_AfterWithdrawn() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.AlreadyWithdrawn.selector, id));
        _deposit(bob, id, 1);
    }

    function test_RevertDeposit_NoAllowanceOrBalance() public {
        uint256 id = _create(alice, 0, 0);
        vm.prank(alice);
        usdc.approve(address(vault), 0);
        vm.expectRevert();
        _deposit(alice, id, 1);
        assertEq(vault.getVault(id).balance, 0);
    }

    // ───────────── withdraw: fee rule ─────────────

    function _assertWithdraw(uint256 id, address who, uint256 payout, uint256 fee) internal {
        uint256 ownerBefore = usdc.balanceOf(who);
        uint256 feesBefore = vault.accruedFees();
        (uint256 pPayout, uint256 pFee,) = vault.previewWithdraw(id);
        assertEq(pPayout, payout, "preview payout");
        assertEq(pFee, fee, "preview fee");

        vm.expectEmit(true, false, false, true, address(vault));
        emit BachatVaultV2.Withdrawn(id, payout, fee);
        _withdraw(who, id);

        assertEq(usdc.balanceOf(who) - ownerBefore, payout, "actual payout");
        assertEq(vault.accruedFees() - feesBefore, fee, "actual fee");
        assertEq(payout + fee, pPayout + pFee);
        BachatVaultV2.Vault memory v = vault.getVault(id);
        assertTrue(v.withdrawn);
        assertEq(v.balance, 0);
    }

    function test_Withdraw_FeeBeforeUnlockDate() public {
        uint256 id = _create(alice, 0, block.timestamp + 30 days);
        _deposit(alice, id, AMOUNT);
        (, , bool early) = vault.previewWithdraw(id);
        assertTrue(early);
        _assertWithdraw(id, alice, 980e6, 20e6);
        assertEq(usdc.balanceOf(address(vault)), 20e6, "fee stays in contract");
    }

    function test_Withdraw_FeeBeforeUnlockEvenIfTargetMet() public {
        uint256 id = _create(alice, AMOUNT, block.timestamp + 30 days);
        _deposit(alice, id, AMOUNT * 2);
        _assertWithdraw(id, alice, 1960e6, 40e6);
    }

    function test_Withdraw_OneSecondBeforeUnlockStillCharged() public {
        uint256 unlock = block.timestamp + 30 days;
        uint256 id = _create(alice, 0, unlock);
        _deposit(alice, id, AMOUNT);
        vm.warp(unlock - 1);
        _assertWithdraw(id, alice, 980e6, 20e6);
    }

    function test_Withdraw_NoFeeExactlyAtUnlockTime() public {
        uint256 unlock = block.timestamp + 30 days;
        uint256 id = _create(alice, AMOUNT * 10, unlock);
        _deposit(alice, id, AMOUNT);
        vm.warp(unlock);
        _assertWithdraw(id, alice, AMOUNT, 0);
    }

    function test_Withdraw_NoFeeAfterUnlockEvenIfTargetUnmet() public {
        uint256 unlock = block.timestamp + 30 days;
        uint256 id = _create(alice, AMOUNT * 10, unlock);
        _deposit(alice, id, AMOUNT);
        vm.warp(unlock + 365 days);
        (, , bool early) = vault.previewWithdraw(id);
        assertFalse(early);
        _assertWithdraw(id, alice, AMOUNT, 0);
        assertEq(vault.accruedFees(), 0);
    }

    function test_Withdraw_NoDate_FeeWhileTargetUnmet() public {
        uint256 id = _create(alice, 2_000e6, 0);
        _deposit(alice, id, AMOUNT);
        (, , bool early) = vault.previewWithdraw(id);
        assertTrue(early);
        _assertWithdraw(id, alice, 980e6, 20e6);
    }

    function test_Withdraw_NoDate_FeeStopsOnceTargetMetExactly() public {
        uint256 id = _create(alice, AMOUNT, 0);
        _deposit(alice, id, AMOUNT - 1);
        (, uint256 fee,) = vault.previewWithdraw(id);
        assertGt(fee, 0, "one unit short is still early");
        _deposit(bob, id, 1); // a gift can complete the target
        (, uint256 fee2, bool early) = vault.previewWithdraw(id);
        assertEq(fee2, 0);
        assertFalse(early);
        _assertWithdraw(id, alice, AMOUNT, 0);
    }

    function test_Withdraw_NoDate_NoFeeAboveTarget() public {
        uint256 id = _create(alice, AMOUNT, 0);
        _deposit(alice, id, AMOUNT * 3);
        _assertWithdraw(id, alice, AMOUNT * 3, 0);
    }

    function test_Withdraw_NoDateNoTarget_NeverFee() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        (, , bool early) = vault.previewWithdraw(id);
        assertFalse(early);
        _assertWithdraw(id, alice, AMOUNT, 0);
        assertEq(vault.accruedFees(), 0);
    }

    function test_Withdraw_FeeRoundsDown() public {
        uint256[5] memory bals = [uint256(49), 50, 99, 100, 149];
        uint256[5] memory fees = [uint256(0), 1, 1, 2, 2];
        for (uint256 i = 0; i < 5; i++) {
            uint256 id = _create(alice, 0, block.timestamp + 1 days);
            _deposit(alice, id, bals[i]);
            _assertWithdraw(id, alice, bals[i] - fees[i], fees[i]);
        }
    }

    function test_Withdraw_EmptyVaultClosesWithoutTransfer() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        uint256 balBefore = usdc.balanceOf(alice);
        _assertWithdraw(id, alice, 0, 0);
        assertEq(usdc.balanceOf(alice), balBefore);
    }

    // ───────────── withdraw: reverts ─────────────

    function test_RevertWithdraw_NotOwner() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NotOwner.selector, id, bob, alice));
        _withdraw(bob, id);
    }

    function test_RevertWithdraw_FeeRecipientIsNotAnOwner() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NotOwner.selector, id, feeRecipient, alice));
        _withdraw(feeRecipient, id);
    }

    function test_RevertWithdraw_Twice() public {
        uint256 id = _create(alice, 0, 0);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.AlreadyWithdrawn.selector, id));
        _withdraw(alice, id);
        assertEq(usdc.balanceOf(alice), INITIAL, "paid exactly once");
    }

    function test_RevertWithdraw_InvalidVaultIds() public {
        _create(alice, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 0));
        _withdraw(alice, 0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 2));
        _withdraw(alice, 2);
    }

    // ───────────── previewWithdraw ─────────────

    function test_Preview_RevertsOnInvalidIds() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 0));
        vault.previewWithdraw(0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.InvalidVaultId.selector, 1));
        vault.previewWithdraw(1);
    }

    function test_Preview_WithdrawnVaultReturnsZeros() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        (uint256 p, uint256 f, bool e) = vault.previewWithdraw(id);
        assertEq(p, 0);
        assertEq(f, 0);
        assertFalse(e);
    }

    function test_Preview_UpdatesAcrossUnlockBoundary() public {
        uint256 unlock = block.timestamp + 10 days;
        uint256 id = _create(alice, 0, unlock);
        _deposit(alice, id, AMOUNT);
        (uint256 p0, uint256 f0, bool e0) = vault.previewWithdraw(id);
        assertEq(p0, 980e6);
        assertEq(f0, 20e6);
        assertTrue(e0);
        vm.warp(unlock);
        (uint256 p1, uint256 f1, bool e1) = vault.previewWithdraw(id);
        assertEq(p1, AMOUNT);
        assertEq(f1, 0);
        assertFalse(e1);
    }

    function test_Preview_CallableByAnyoneAndOnOthersVaults() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        vm.prank(carol);
        (uint256 p, uint256 f,) = vault.previewWithdraw(id);
        assertEq(p + f, AMOUNT);
    }

    // ───────────── claimFees ─────────────

    function test_ClaimFees_PaysRecipientAndEmits() public {
        uint256 a = _create(alice, 0, block.timestamp + 1 days);
        uint256 b = _create(bob, 0, block.timestamp + 1 days);
        _deposit(alice, a, AMOUNT);
        _deposit(bob, b, 2 * AMOUNT);
        _withdraw(alice, a);
        _withdraw(bob, b);
        assertEq(vault.accruedFees(), 60e6, "fees accrue across vaults");
        assertEq(usdc.balanceOf(feeRecipient), 0, "withdraw never pays the recipient directly");

        vm.expectEmit(true, false, false, true, address(vault));
        emit BachatVaultV2.FeesClaimed(feeRecipient, 60e6);
        vm.prank(feeRecipient);
        vault.claimFees();

        assertEq(usdc.balanceOf(feeRecipient), 60e6);
        assertEq(vault.accruedFees(), 0);
        assertEq(usdc.balanceOf(address(vault)), 0);
    }

    function test_RevertClaimFees_NotRecipient() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NotFeeRecipient.selector, alice, feeRecipient));
        vm.prank(alice);
        vault.claimFees();
        assertEq(vault.accruedFees(), 20e6);
    }

    function test_RevertClaimFees_NothingAccrued() public {
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NoAccruedFees.selector, feeRecipient, 0));
        vm.prank(feeRecipient);
        vault.claimFees();
    }

    function test_RevertClaimFees_SecondClaimHasNothing() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.prank(feeRecipient);
        vault.claimFees();
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.NoAccruedFees.selector, feeRecipient, 0));
        vm.prank(feeRecipient);
        vault.claimFees();
    }

    function test_ClaimFees_DoesNotTouchOpenVaultFunds() public {
        uint256 open = _create(bob, 0, 0);
        _deposit(bob, open, AMOUNT);
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        vm.prank(feeRecipient);
        vault.claimFees();
        assertEq(usdc.balanceOf(address(vault)), AMOUNT, "bob's vault funds intact");
        _withdraw(bob, open);
        assertEq(usdc.balanceOf(bob), INITIAL);
    }
}
