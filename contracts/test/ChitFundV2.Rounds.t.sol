// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ChitFundV2} from "../ChitFundV2.sol";
import {ChitFundV2TestBase} from "./ChitFundV2.Base.t.sol";

/// @dev contribute, disburse, settleRound, claim and full cycles.
contract ChitFundV2RoundsTest is ChitFundV2TestBase {
    // ───────────── contribute ─────────────

    function test_Contribute_PullsInstallmentAndEmits() public {
        uint256 id = _start3(K);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Contributed(id, 1, alice, C);
        _pay(id, alice);

        assertTrue(chit.hasPaid(id, 1, alice));
        assertFalse(chit.hasPaid(id, 1, bob));
        assertEq(chit.roundReceived(id, 1), C);
        assertEq(usdc.balanceOf(alice), INITIAL - K * C - C);
        assertFalse(chit.isRoundComplete(id));
    }

    function test_Contribute_AllPaidMakesRoundComplete() public {
        uint256 id = _start3(K);
        _payAll3(id);
        assertTrue(chit.isRoundComplete(id));
        assertEq(chit.roundReceived(id, 1), 3 * C);
    }

    function test_RevertContribute_DoublePay() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.AlreadyPaid.selector, id, 1, alice));
        vm.prank(alice);
        chit.contribute(id);
        assertEq(chit.roundReceived(id, 1), C);
    }

    function test_RevertContribute_NonMember() public {
        uint256 id = _start3(K);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.NotMember.selector, id, outsider));
        vm.prank(outsider);
        chit.contribute(id);
    }

    function test_RevertContribute_WhileForming() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotActive.selector, id, ChitFundV2.FundState.Forming)
        );
        vm.prank(alice);
        chit.contribute(id);
    }

    function test_RevertContribute_Cancelled() public {
        uint256 id = _create3(K);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotActive.selector, id, ChitFundV2.FundState.Cancelled)
        );
        vm.prank(alice);
        chit.contribute(id);
    }

    function test_RevertContribute_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 9));
        vm.prank(alice);
        chit.contribute(9);
    }

    function test_Contribute_LateButBeforeSettleIsAccepted() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        _pay(id, bob);
        vm.warp(_deadline(id) + 5 hours);
        _pay(id, carol);
        assertTrue(chit.isRoundComplete(id));
        assertEq(chit.roundReceived(id, 1), 3 * C);
    }

    // ───────────── disburse ─────────────

    function test_Disburse_CreditsRecipientAndAdvancesRound() public {
        uint256 id = _start3(K);
        _payAll3(id);
        vm.warp(block.timestamp + 2 hours);

        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Disbursed(id, 1, alice, 3 * C);
        vm.prank(outsider); // anyone may disburse
        chit.disburse(id);

        assertEq(chit.pendingClaims(alice), 3 * C);
        assertEq(chit.roundReceived(id, 1), 0);
        ChitFundV2.Fund memory f = chit.getFund(id);
        assertEq(f.currentRound, 2);
        assertEq(f.roundDeadline, block.timestamp + DUR);
        assertEq(uint8(f.state), uint8(ChitFundV2.FundState.Active));
        assertFalse(chit.hasPaid(id, 2, alice), "fresh round starts unpaid");
        assertFalse(chit.isRoundComplete(id));
    }

    function test_RevertDisburse_RoundIncomplete() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        _pay(id, bob);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.RoundNotComplete.selector, id, 1));
        chit.disburse(id);
    }

    function test_RevertDisburse_Twice_SecondCallSeesNextRound() public {
        uint256 id = _start3(K);
        _payAll3(id);
        chit.disburse(id);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.RoundNotComplete.selector, id, 2));
        chit.disburse(id);
        assertEq(chit.pendingClaims(alice), 3 * C, "round 1 paid out exactly once");
        assertEq(chit.pendingClaims(bob), 0);
    }

    function test_RevertDisburse_WhileForming() public {
        uint256 id = _create3(K);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotActive.selector, id, ChitFundV2.FundState.Forming)
        );
        chit.disburse(id);
    }

    function test_RevertDisburse_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 0));
        chit.disburse(0);
    }

    function test_CompletedFund_RejectsFurtherRoundActions() public {
        uint256 id = _start3(K);
        for (uint256 r = 0; r < 3; r++) {
            _payAll3(id);
            chit.disburse(id);
        }
        ChitFundV2.Fund memory f = chit.getFund(id);
        assertEq(uint8(f.state), uint8(ChitFundV2.FundState.Completed));
        assertEq(f.currentRound, 3, "stays at N on completion");
        assertEq(f.roundDeadline, 0);

        bytes memory err = abi.encodeWithSelector(
            ChitFundV2.FundNotActive.selector, id, ChitFundV2.FundState.Completed
        );
        vm.expectRevert(err);
        chit.disburse(id);
        vm.expectRevert(err);
        chit.settleRound(id);
        vm.expectRevert(err);
        vm.prank(alice);
        chit.contribute(id);
        assertFalse(chit.isRoundComplete(id));
    }

    function test_Completion_EmitsFundCompleted() public {
        uint256 id = _start3(K);
        for (uint256 r = 0; r < 2; r++) {
            _payAll3(id);
            chit.disburse(id);
        }
        _payAll3(id);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Disbursed(id, 3, carol, 3 * C);
        vm.expectEmit(true, false, false, false, address(chit));
        emit ChitFundV2.FundCompleted(id);
        chit.disburse(id);
    }

    // ───────────── settleRound ─────────────

    function test_RevertSettle_BeforeDeadline() public {
        uint256 id = _start3(K);
        uint256 dl = _deadline(id);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.RoundDeadlineNotPassed.selector, id, 1, dl));
        chit.settleRound(id);
    }

    function test_RevertSettle_ExactlyAtDeadline() public {
        uint256 id = _start3(K);
        uint256 dl = _deadline(id);
        vm.warp(dl);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.RoundDeadlineNotPassed.selector, id, 1, dl));
        chit.settleRound(id);
    }

    function test_RevertSettle_WhileForming() public {
        uint256 id = _create3(K);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotActive.selector, id, ChitFundV2.FundState.Forming)
        );
        chit.settleRound(id);
    }

    function test_RevertSettle_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 4));
        chit.settleRound(4);
    }

    function test_Settle_CoversMissedInstallmentFromDeposit() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        _pay(id, bob);
        vm.warp(_deadline(id) + 1);

        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.DepositCovered(id, 1, carol, C);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Disbursed(id, 1, alice, 3 * C);
        vm.prank(outsider);
        chit.settleRound(id);

        assertEq(chit.deposit(id, carol), K * C - C);
        assertEq(chit.pendingClaims(alice), 3 * C);
        assertTrue(chit.hasPaid(id, 1, carol));
        assertEq(chit.getFund(id).currentRound, 2);
        assertEq(usdc.balanceOf(carol), INITIAL - K * C, "carol wallet untouched");
    }

    function test_Settle_AllPaidAfterDeadlineJustDisburses() public {
        uint256 id = _start3(K);
        _payAll3(id);
        vm.warp(_deadline(id) + 1);
        chit.settleRound(id);
        assertEq(chit.pendingClaims(alice), 3 * C);
        assertEq(chit.deposit(id, alice), K * C);
        assertEq(chit.deposit(id, bob), K * C);
        assertEq(chit.deposit(id, carol), K * C);
    }

    function test_Settle_CoversSeveralDefaultersInOneCall() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        _warpAndSettle(id);
        assertEq(chit.deposit(id, bob), K * C - C);
        assertEq(chit.deposit(id, carol), K * C - C);
        assertEq(chit.deposit(id, alice), K * C);
        assertEq(chit.pendingClaims(alice), 3 * C);
    }

    function test_Settle_ShortPotWhenDepositExhausted() public {
        uint256 id = _start3(1); // deposit covers a single installment
        // round 1: carol misses; deposit goes 100 -> 0
        _pay(id, alice);
        _pay(id, bob);
        _warpAndSettle(id);
        assertEq(chit.deposit(id, carol), 0);
        assertEq(chit.pendingClaims(alice), 3 * C);

        // round 2: carol misses again; nothing left to cover -> short pot for bob
        _pay(id, alice);
        _pay(id, bob);
        vm.warp(_deadline(id) + 1);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.DepositCovered(id, 2, carol, 0);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Disbursed(id, 2, bob, 2 * C);
        chit.settleRound(id);

        assertEq(chit.pendingClaims(bob), 2 * C, "short pot");
        assertTrue(chit.hasPaid(id, 2, carol), "marked settled even with zero cover");
        assertEq(chit.getFund(id).currentRound, 3);
    }

    function test_Settle_CoverIsMinOfInstallmentAndDeposit() public {
        // K=1: carol is covered once, then covers 0 while bob (now also in default) is covered once.
        uint256 id = _start3(1);
        _pay(id, alice);
        _pay(id, bob);
        _warpAndSettle(id); // carol covered 100 -> deposit 0
        assertEq(chit.deposit(id, carol), 0);
        _pay(id, alice);
        _warpAndSettle(id); // bob + carol default; bob covered 100 (deposit 0), carol covers 0
        assertEq(chit.deposit(id, bob), 0);
        assertEq(chit.pendingClaims(bob), C + C, "alice paid + bob covered; carol 0");
    }

    // ───────────── claim ─────────────

    function test_Claim_PaysPendingAndEmits() public {
        uint256 id = _start3(K);
        _payAll3(id);
        chit.disburse(id);
        uint256 before_ = usdc.balanceOf(alice);

        vm.expectEmit(true, false, false, true, address(chit));
        emit ChitFundV2.Claimed(alice, 3 * C);
        vm.prank(alice);
        chit.claim();

        assertEq(usdc.balanceOf(alice), before_ + 3 * C);
        assertEq(chit.pendingClaims(alice), 0);
    }

    function test_Claim_SecondCallIsNoOp() public {
        uint256 id = _start3(K);
        _payAll3(id);
        chit.disburse(id);
        vm.prank(alice);
        chit.claim();
        uint256 bal = usdc.balanceOf(alice);
        vm.prank(alice);
        chit.claim();
        assertEq(usdc.balanceOf(alice), bal);
    }

    function test_Claim_ZeroPendingNoOpNoRevert() public {
        uint256 bal = usdc.balanceOf(outsider);
        vm.prank(outsider);
        chit.claim();
        assertEq(usdc.balanceOf(outsider), bal);
    }

    function test_Claim_OnlyPaysCaller() public {
        uint256 id = _start3(K);
        _payAll3(id);
        chit.disburse(id);
        vm.prank(bob);
        chit.claim();
        assertEq(chit.pendingClaims(alice), 3 * C, "alice claim untouched");
    }

    function test_Claim_AggregatesAcrossFunds() public {
        uint256 a = _start3(K);
        uint256 b = _start3(K);
        _payAll3(a);
        _payAll3(b);
        chit.disburse(a);
        chit.disburse(b);
        assertEq(chit.pendingClaims(alice), 6 * C);
        uint256 bal = usdc.balanceOf(alice);
        vm.prank(alice);
        chit.claim();
        assertEq(usdc.balanceOf(alice), bal + 6 * C);
    }

    // ───────────── full cycles ─────────────

    function test_FullCycle_AllPay_EveryoneNetsZeroAndContractDrains() public {
        uint256 id = _start3(K);
        for (uint256 r = 0; r < 3; r++) {
            _payAll3(id);
            assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));
            chit.disburse(id);
            assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));
        }
        address[3] memory ms = [alice, bob, carol];
        for (uint256 i = 0; i < 3; i++) {
            vm.startPrank(ms[i]);
            chit.claim();
            chit.withdrawDeposit(id);
            vm.stopPrank();
            assertEq(usdc.balanceOf(ms[i]), INITIAL, "no gain, no loss");
        }
        assertEq(usdc.balanceOf(address(chit)), 0);
    }

    /// @dev carol (round-3 recipient) never pays; K=2 so deposit covers rounds 1 and 2 only.
    function test_FullCycle_OneMemberNeverPays_AccountingStaysCorrect() public {
        uint256 id = _start3(K);
        assertEq(usdc.balanceOf(address(chit)), 6 * C);

        // Round 1: deposit left 100 for carol.
        _pay(id, alice);
        _pay(id, bob);
        _warpAndSettle(id);
        assertEq(chit.deposit(id, carol), C);
        assertEq(chit.pendingClaims(alice), 3 * C);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));

        // Round 2: deposit exhausted, pot still full.
        _pay(id, alice);
        _pay(id, bob);
        _warpAndSettle(id);
        assertEq(chit.deposit(id, carol), 0);
        assertEq(chit.pendingClaims(bob), 3 * C);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));

        // Round 3: carol is the recipient, still pays nothing; deposit empty -> short pot.
        _pay(id, alice);
        _pay(id, bob);
        vm.warp(_deadline(id) + 1);
        vm.expectEmit(true, true, true, true, address(chit));
        emit ChitFundV2.Disbursed(id, 3, carol, 2 * C);
        vm.expectEmit(true, false, false, false, address(chit));
        emit ChitFundV2.FundCompleted(id);
        chit.settleRound(id);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Completed));
        assertEq(chit.pendingClaims(carol), 2 * C);
        assertEq(usdc.balanceOf(address(chit)), _accounted(1, _actors3()));
        assertEq(usdc.balanceOf(address(chit)), 12 * C, "alice+bob deposits 400 + pots 800");

        // Settle everything: carol has no deposit to withdraw.
        vm.prank(carol);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.NothingToWithdraw.selector, id, carol));
        chit.withdrawDeposit(id);

        address[3] memory ms = [alice, bob, carol];
        for (uint256 i = 0; i < 3; i++) {
            vm.startPrank(ms[i]);
            chit.claim();
            if (chit.deposit(id, ms[i]) > 0) chit.withdrawDeposit(id);
            vm.stopPrank();
        }
        assertEq(usdc.balanceOf(address(chit)), 0, "nothing stranded");
        // Alice/Bob/Carol each contributed exactly what they received back: group is closed.
        assertEq(usdc.balanceOf(alice), INITIAL);
        assertEq(usdc.balanceOf(bob), INITIAL);
        assertEq(usdc.balanceOf(carol), INITIAL);
    }

    function test_FullCycle_RefundAfterCompletionIsRemainderOnly() public {
        uint256 id = _start3(K);
        _pay(id, alice);
        _pay(id, bob);
        _warpAndSettle(id); // carol covered once
        _payAll3(id);
        chit.disburse(id);
        _payAll3(id);
        chit.disburse(id);

        vm.prank(carol);
        chit.withdrawDeposit(id);
        // before claiming pots: -200 deposit, -200 contributions (r2, r3), +100 refund
        assertEq(usdc.balanceOf(carol), INITIAL - 3 * C);
        vm.prank(alice);
        chit.withdrawDeposit(id);
        // -200 deposit, -300 contributions, +200 full refund
        assertEq(usdc.balanceOf(alice), INITIAL - 3 * C);
    }

    function test_Settle_ThenDisburseSameRoundCannotDoublePay() public {
        uint256 id = _start3(K);
        _warpAndSettle(id); // everyone defaults, everyone covered
        assertEq(chit.pendingClaims(alice), 3 * C);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.RoundNotComplete.selector, id, 2));
        chit.disburse(id);
        assertEq(chit.pendingClaims(alice), 3 * C);
    }
}
