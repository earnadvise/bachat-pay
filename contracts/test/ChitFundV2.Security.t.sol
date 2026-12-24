// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ChitFundV2} from "../ChitFundV2.sol";
import {ChitFundV2TestBase} from "./ChitFundV2.Base.t.sol";
import {FeeToken, HookToken, ReentrantAttacker, ITestToken} from "../test-helpers/TestTokens.sol";

/// @dev Fee-on-transfer / short-receipt / over-receipt tokens must be rejected.
contract ChitFundV2FeeTokenTest is ChitFundV2TestBase {
    function _deployToken() internal override returns (address) {
        return address(new FeeToken());
    }

    function _feeToken() internal view returns (FeeToken) {
        return FeeToken(address(usdc));
    }

    function test_ZeroFeeTokenBehavesLikeExactToken() public {
        uint256 id = _start3(K);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Active));
    }

    function test_RevertJoin_FeeOnTransferToken() public {
        uint256 id = _create3(K);
        _feeToken().setFees(100, 0, 0); // 1%
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.UnexpectedTransferAmount.selector, K * C, K * C * 99 / 100));
        vm.prank(alice);
        chit.joinFund(id);
        // whole tx rolled back
        assertFalse(chit.joined(id, alice));
        assertEq(chit.deposit(id, alice), 0);
        assertEq(chit.getFund(id).joinedCount, 0);
        assertEq(usdc.balanceOf(address(chit)), 0);
    }

    function test_RevertJoin_OneUnitShortReceipt() public {
        uint256 id = _create3(K);
        _feeToken().setFees(0, 1, 0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.UnexpectedTransferAmount.selector, K * C, K * C - 1));
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_ZeroReceipt() public {
        uint256 id = _create3(K);
        _feeToken().setFees(10_000, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.UnexpectedTransferAmount.selector, K * C, 0));
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_OverReceipt() public {
        uint256 id = _create3(K);
        _feeToken().setFees(0, 0, 1);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.UnexpectedTransferAmount.selector, K * C, K * C + 1));
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertContribute_FeeOnTransferToken_NoPhantomCredit() public {
        uint256 id = _start3(K);
        _feeToken().setFees(100, 0, 0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.UnexpectedTransferAmount.selector, C, C * 99 / 100));
        vm.prank(alice);
        chit.contribute(id);
        assertFalse(chit.hasPaid(id, 1, alice));
        assertEq(chit.roundReceived(id, 1), 0);
    }

    function test_FeeTokenAfterStart_SettleStillWorksSinceItMovesNoTokensIn() public {
        // settleRound/disburse never pull tokens; deposits already locked can still cover.
        uint256 id = _start3(K);
        _feeToken().setFees(100, 0, 0);
        _warpAndSettle(id);
        assertEq(chit.pendingClaims(alice), 3 * C);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));
    }
}

/// @dev Blocklist (S6) and reentrancy using HookToken + ReentrantAttacker.
contract ChitFundV2HookTokenTest is ChitFundV2TestBase {
    ReentrantAttacker internal attacker;

    function _deployToken() internal override returns (address) {
        return address(new HookToken());
    }

    function _hook() internal view returns (HookToken) {
        return HookToken(address(usdc));
    }

    // ───────────── blocklist: only the blocked address is affected (S6) ─────────────

    function test_BlockedRecipient_OnlyBlocksOwnClaimAndRefund() public {
        uint256 id = _start3(3); // deposit covers every round
        _payAll3(id);
        _hook().setBlocked(alice, true);
        chit.disburse(id); // no token movement -> unaffected

        vm.prank(alice);
        vm.expectRevert();
        chit.claim();
        assertEq(chit.pendingClaims(alice), 3 * C, "claim preserved after failed transfer");

        // alice can no longer pay; deposit covers her in rounds 2 and 3
        _pay(id, bob);
        _pay(id, carol);
        _warpAndSettle(id);
        _pay(id, bob);
        _pay(id, carol);
        _warpAndSettle(id);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Completed));
        assertEq(chit.deposit(id, alice), C);

        // bob and carol are unaffected
        vm.prank(bob);
        chit.claim();
        vm.prank(carol);
        chit.claim();
        vm.prank(bob);
        chit.withdrawDeposit(id);
        vm.prank(carol);
        chit.withdrawDeposit(id);

        // alice's refund also fails, state preserved
        vm.prank(alice);
        vm.expectRevert();
        chit.withdrawDeposit(id);
        assertEq(chit.deposit(id, alice), C);
        assertEq(usdc.balanceOf(address(chit)), 3 * C + C);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));

        // once unblocked everything is recoverable
        _hook().setBlocked(alice, false);
        vm.startPrank(alice);
        chit.claim();
        chit.withdrawDeposit(id);
        vm.stopPrank();
        assertEq(usdc.balanceOf(address(chit)), 0);
    }

    // ───────────── reentrancy ─────────────

    function _setupAttackFund() internal returns (uint256 id) {
        attacker = new ReentrantAttacker();
        usdc.mint(address(attacker), INITIAL);
        attacker.exec(address(usdc), abi.encodeCall(ITestToken.approve, (address(chit), type(uint256).max)));
        address[] memory m = new address[](3);
        m[0] = address(attacker);
        m[1] = bob;
        m[2] = carol;
        vm.prank(creator);
        id = chit.createFund("A", C, m, DUR, 1);
        attacker.exec(address(chit), abi.encodeCall(chit.joinFund, (id)));
        _join(id, bob);
        _join(id, carol);
    }

    function _payRound(uint256 id, bool andDisburse) internal {
        attacker.exec(address(chit), abi.encodeCall(chit.contribute, (id)));
        _pay(id, bob);
        _pay(id, carol);
        if (andDisburse) chit.disburse(id);
    }

    function test_Reentrancy_ClaimCannotBeReenteredToDoubleClaim() public {
        uint256 id = _setupAttackFund();
        _payRound(id, true); // attacker is round-1 recipient
        assertEq(chit.pendingClaims(address(attacker)), 3 * C);
        _hook().setNotify(address(attacker), true);
        attacker.arm(address(chit), abi.encodeCall(chit.claim, ()), false);

        uint256 before_ = usdc.balanceOf(address(attacker));
        attacker.exec(address(chit), abi.encodeCall(chit.claim, ()));

        assertEq(attacker.hits(), 1, "hook fired");
        assertFalse(attacker.lastOk(), "re-entrant claim rejected");
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(usdc.balanceOf(address(attacker)), before_ + 3 * C, "paid exactly once");
        assertEq(chit.pendingClaims(address(attacker)), 0);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _members3WithAttacker()));
    }

    function test_Reentrancy_BubbledRevertRollsBackClaim() public {
        uint256 id = _setupAttackFund();
        _payRound(id, true);
        _hook().setNotify(address(attacker), true);
        attacker.arm(address(chit), abi.encodeCall(chit.claim, ()), true);

        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        attacker.exec(address(chit), abi.encodeCall(chit.claim, ()));
        assertEq(chit.pendingClaims(address(attacker)), 3 * C, "claim intact after rollback");
    }

    function test_Reentrancy_ClaimCannotReenterDisburse() public {
        uint256 id = _setupAttackFund();
        _payRound(id, true);
        _payRound(id, false); // round 2 complete but not yet disbursed
        _hook().setNotify(address(attacker), true);
        attacker.arm(address(chit), abi.encodeCall(chit.disburse, (id)), false);

        attacker.exec(address(chit), abi.encodeCall(chit.claim, ()));
        assertFalse(attacker.lastOk());
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(chit.getFund(id).currentRound, 2, "round not advanced via reentrancy");
        assertEq(chit.pendingClaims(bob), 0);
    }

    function test_Reentrancy_WithdrawDepositCannotBeReentered() public {
        uint256 id = _setupAttackFund();
        _payRound(id, true);
        _payRound(id, true);
        _payRound(id, true);
        attacker.exec(address(chit), abi.encodeCall(chit.claim, ())); // unarmed; hook just counts
        _hook().setNotify(address(attacker), true);
        attacker.arm(address(chit), abi.encodeCall(chit.withdrawDeposit, (id)), false);

        uint256 before_ = usdc.balanceOf(address(attacker));
        attacker.exec(address(chit), abi.encodeCall(chit.withdrawDeposit, (id)));

        assertFalse(attacker.lastOk());
        assertEq(bytes4(attacker.lastRet()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(usdc.balanceOf(address(attacker)), before_ + C, "refunded once");
        assertEq(chit.deposit(id, address(attacker)), 0);
    }

    function _members3WithAttacker() internal view returns (address[] memory a) {
        a = new address[](3);
        a[0] = address(attacker);
        a[1] = bob;
        a[2] = carol;
    }
}
