// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {BachatVaultV2} from "../BachatVaultV2.sol";
import {BachatVaultV2TestBase} from "./BachatVaultV2.Base.t.sol";
import {FeeToken, HookToken, ReentrantAttacker, ITestToken} from "../test-helpers/TestTokens.sol";

/// @dev deposit() credits only what the vault actually receives.
contract BachatVaultV2FeeTokenTest is BachatVaultV2TestBase {
    function _deployToken() internal override returns (address) {
        return address(new FeeToken());
    }

    function _feeToken() internal view returns (FeeToken) {
        return FeeToken(address(usdc));
    }

    function test_Deposit_CreditsActualReceiptNotRequested() public {
        uint256 id = _create(alice, 0, 0);
        _feeToken().setFees(100, 0, 0); // 1%
        vm.expectEmit(true, false, false, true, address(vault));
        emit BachatVaultV2.Deposited(id, 990e6);
        _deposit(alice, id, AMOUNT);

        assertEq(vault.getVault(id).balance, 990e6);
        assertEq(usdc.balanceOf(address(vault)), 990e6, "credit equals tokens held");
    }

    function test_Deposit_OverReceiptCreditsActualBalanceIncrease() public {
        uint256 id = _create(alice, 0, 0);
        _feeToken().setFees(0, 0, 5);
        _deposit(alice, id, AMOUNT);
        assertEq(vault.getVault(id).balance, AMOUNT + 5);
        assertEq(usdc.balanceOf(address(vault)), AMOUNT + 5);
    }

    function test_RevertDeposit_ZeroReceipt() public {
        uint256 id = _create(alice, 0, 0);
        _feeToken().setFees(10_000, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(BachatVaultV2.ZeroAmount.selector, id, 0));
        _deposit(alice, id, AMOUNT);
        assertEq(vault.getVault(id).balance, 0);
    }

    function test_ShortReceipt_VaultStaysSolventForWithdrawalAndFees() public {
        uint256 id = _create(alice, 0, block.timestamp + 1 days);
        _feeToken().setFees(100, 0, 0);
        _deposit(alice, id, AMOUNT); // credited 990e6
        _feeToken().setFees(0, 0, 0); // exact token again for payouts
        _withdraw(alice, id);
        assertEq(vault.accruedFees(), 990e6 / 50);
        assertEq(usdc.balanceOf(address(vault)), vault.accruedFees(), "only the fee remains");
        vm.prank(feeRecipient);
        vault.claimFees();
        assertEq(usdc.balanceOf(address(vault)), 0);
    }
}

/// @dev Recipient independence (S4) and reentrancy.
contract BachatVaultV2HookTokenTest is BachatVaultV2TestBase {
    ReentrantAttacker internal attacker;

    function _deployToken() internal override returns (address) {
        return address(new HookToken());
    }

    function _hook() internal view returns (HookToken) {
        return HookToken(address(usdc));
    }

    // ───────────── S4: withdrawal can't depend on the fee recipient ─────────────

    function test_BlockedFeeRecipient_CannotBlockWithdrawals() public {
        uint256 id = _create(alice, 0, block.timestamp + 30 days);
        _deposit(alice, id, AMOUNT);
        _hook().setBlocked(feeRecipient, true);

        _withdraw(alice, id); // early withdraw works regardless
        assertEq(usdc.balanceOf(alice), INITIAL - 20e6);
        assertEq(vault.accruedFees(), 20e6);

        vm.prank(feeRecipient);
        vm.expectRevert();
        vault.claimFees();
        assertEq(vault.accruedFees(), 20e6, "fees preserved after failed claim");

        _hook().setBlocked(feeRecipient, false);
        vm.prank(feeRecipient);
        vault.claimFees();
        assertEq(usdc.balanceOf(feeRecipient), 20e6);
    }

    function test_FeeRecipientNeverReceivesTokensDuringWithdraw() public {
        uint256 id = _create(alice, 0, block.timestamp + 30 days);
        _deposit(alice, id, AMOUNT);
        _withdraw(alice, id);
        assertEq(usdc.balanceOf(feeRecipient), 0);
    }

    function test_BlockedOwner_OnlyBlocksOwnWithdrawal() public {
        uint256 a = _create(alice, 0, 0);
        uint256 b = _create(bob, 0, 0);
        _deposit(alice, a, AMOUNT);
        _deposit(bob, b, AMOUNT);
        _hook().setBlocked(alice, true);

        vm.expectRevert();
        _withdraw(alice, a);
        BachatVaultV2.Vault memory v = vault.getVault(a);
        assertFalse(v.withdrawn, "failed transfer rolls back accounting");
        assertEq(v.balance, AMOUNT);

        _withdraw(bob, b);
        assertEq(usdc.balanceOf(bob), INITIAL);

        _hook().setBlocked(alice, false);
        _withdraw(alice, a);
        assertEq(usdc.balanceOf(alice), INITIAL);
    }

    // ───────────── reentrancy ─────────────

    function _attackerVault(uint256 target, uint256 unlock) internal returns (uint256 id) {
        attacker = new ReentrantAttacker();
        usdc.mint(address(attacker), INITIAL);
        attacker.exec(address(usdc), abi.encodeCall(ITestToken.approve, (address(vault), type(uint256).max)));
        bytes memory ret = attacker.exec(address(vault), abi.encodeCall(vault.createVault, ("atk", target, unlock)));
        id = abi.decode(ret, (uint256));
        attacker.exec(address(vault), abi.encodeCall(vault.deposit, (id, AMOUNT)));
        _hook().setNotify(address(attacker), true);
    }

    function test_Reentrancy_WithdrawCannotBeReenteredToDrain() public {
        uint256 id = _attackerVault(0, 0);
        // a second honest vault gives the attacker something to steal
        uint256 other = _create(bob, 0, 0);
        _deposit(bob, other, AMOUNT);
        attacker.arm(address(vault), abi.encodeCall(vault.withdraw, (id)), false);

        uint256 before_ = usdc.balanceOf(address(attacker));
        attacker.exec(address(vault), abi.encodeCall(vault.withdraw, (id)));

        assertEq(attacker.hits(), 1);
        assertFalse(attacker.lastOk());
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(usdc.balanceOf(address(attacker)) - before_, AMOUNT, "paid once");
        assertEq(usdc.balanceOf(address(vault)), AMOUNT, "bob's funds intact");
    }

    function test_Reentrancy_BubbledRevertRollsBackWithdraw() public {
        uint256 id = _attackerVault(0, 0);
        attacker.arm(address(vault), abi.encodeCall(vault.withdraw, (id)), true);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        attacker.exec(address(vault), abi.encodeCall(vault.withdraw, (id)));
        assertFalse(vault.getVault(id).withdrawn);
        assertEq(vault.getVault(id).balance, AMOUNT);
    }

    function test_Reentrancy_WithdrawCannotReenterDeposit() public {
        uint256 id = _attackerVault(0, block.timestamp + 1 days);
        attacker.arm(address(vault), abi.encodeCall(vault.deposit, (id, 1)), false);
        attacker.exec(address(vault), abi.encodeCall(vault.withdraw, (id)));
        assertFalse(attacker.lastOk());
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(vault.getVault(id).balance, 0, "reentrant deposit did not land");
    }

    function test_Reentrancy_ClaimFeesCannotBeReentered() public {
        attacker = new ReentrantAttacker();
        BachatVaultV2 v2 = new BachatVaultV2(address(usdc), address(attacker));
        vm.prank(alice);
        usdc.approve(address(v2), type(uint256).max);
        vm.startPrank(alice);
        uint256 id = v2.createVault("g", 0, block.timestamp + 1 days);
        v2.deposit(id, AMOUNT);
        v2.withdraw(id);
        vm.stopPrank();
        assertEq(v2.accruedFees(), 20e6);

        _hook().setNotify(address(attacker), true);
        attacker.arm(address(v2), abi.encodeCall(v2.claimFees, ()), false);
        attacker.exec(address(v2), abi.encodeCall(v2.claimFees, ()));

        assertFalse(attacker.lastOk());
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(usdc.balanceOf(address(attacker)), 20e6, "fees paid once");
        assertEq(v2.accruedFees(), 0);
    }
}
