// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ChitFundV2} from "../ChitFundV2.sol";
import {ChitFundV2TestBase} from "./ChitFundV2.Base.t.sol";

/// @dev Constructor, createFund, joinFund, cancelFund, withdrawDeposit.
contract ChitFundV2LifecycleTest is ChitFundV2TestBase {
    // ───────────── constructor ─────────────

    function test_Constructor_StoresToken() public view {
        assertEq(chit.usdcToken(), address(usdc));
        assertEq(chit.totalFunds(), 0);
        assertEq(chit.MAX_MEMBERS(), 20);
        assertEq(chit.MIN_ROUND_DURATION(), 1 hours);
        assertEq(chit.JOIN_WINDOW(), 7 days);
    }

    function test_RevertConstructor_ZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.ZeroAddress.selector, address(0)));
        new ChitFundV2(address(0));
    }

    function test_RevertConstructor_NoCode() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidToken.selector, alice));
        new ChitFundV2(alice);
    }

    // ───────────── createFund ─────────────

    function test_CreateFund_StoresRulesAndEmits() public {
        vm.expectEmit(true, true, false, true, address(chit));
        emit ChitFundV2.FundCreated(1, creator, "Circle", C, 3);
        uint256 id = _create3(K);

        assertEq(id, 1);
        assertEq(chit.totalFunds(), 1);
        ChitFundV2.Fund memory f = chit.getFund(id);
        assertEq(f.creator, creator);
        assertEq(f.name, "Circle");
        assertEq(f.installment, C);
        assertEq(f.depositRounds, K);
        assertEq(f.totalRounds, 3);
        assertEq(f.roundDuration, DUR);
        assertEq(f.joinDeadline, block.timestamp + 7 days);
        assertEq(f.joinedCount, 0);
        assertEq(f.currentRound, 0);
        assertEq(uint8(f.state), uint8(ChitFundV2.FundState.Forming));
        assertEq(f.members.length, 3);
        assertEq(f.members[0], alice);
        assertEq(f.members[2], carol);
        assertEq(chit.requiredDeposit(id), K * C);
    }

    function test_CreateFund_IdsIncrement() public {
        assertEq(_create3(1), 1);
        assertEq(_create3(1), 2);
        assertEq(chit.totalFunds(), 2);
    }

    function test_CreateFund_AcceptsMinMembers() public {
        address[] memory m = _membersN(2);
        vm.prank(creator);
        uint256 id = chit.createFund("two", C, m, DUR, 2);
        assertEq(chit.getFund(id).totalRounds, 2);
    }

    function test_CreateFund_AcceptsMaxMembers() public {
        address[] memory m = _membersN(20);
        vm.prank(creator);
        uint256 id = chit.createFund("twenty", C, m, DUR, 20);
        assertEq(chit.getFund(id).totalRounds, 20);
        assertEq(chit.requiredDeposit(id), 20 * C);
    }

    function test_CreateFund_AcceptsDepositRoundsBounds() public {
        vm.prank(creator);
        chit.createFund("k1", C, _members3(), DUR, 1);
        vm.prank(creator);
        chit.createFund("kN", C, _members3(), DUR, 3);
        assertEq(chit.requiredDeposit(1), C);
        assertEq(chit.requiredDeposit(2), 3 * C);
    }

    function test_CreateFund_AcceptsMinDuration() public {
        vm.prank(creator);
        chit.createFund("fast", C, _members3(), 1 hours, 1);
        assertEq(chit.getFund(1).roundDuration, 1 hours);
    }

    function test_RevertCreate_OneMember() public {
        address[] memory m = _membersN(1);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidMembers.selector, 1, address(0)));
        chit.createFund("x", C, m, DUR, 1);
    }

    function test_RevertCreate_NoMembers() public {
        address[] memory m = new address[](0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidMembers.selector, 0, address(0)));
        chit.createFund("x", C, m, DUR, 1);
    }

    function test_RevertCreate_TooManyMembers() public {
        address[] memory m = _membersN(21);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidMembers.selector, 21, address(0)));
        chit.createFund("x", C, m, DUR, 1);
    }

    function test_RevertCreate_ZeroContribution() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.ZeroAmount.selector, 0));
        chit.createFund("x", 0, _members3(), DUR, 1);
    }

    function test_RevertCreate_ZeroDepositRounds() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidDepositRounds.selector, 0, 3));
        chit.createFund("x", C, _members3(), DUR, 0);
    }

    function test_RevertCreate_DepositRoundsAboveMembers() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidDepositRounds.selector, 4, 3));
        chit.createFund("x", C, _members3(), DUR, 4);
    }

    function test_RevertCreate_DurationTooShort() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidRoundDuration.selector, 1 hours - 1, 1 hours));
        chit.createFund("x", C, _members3(), 1 hours - 1, 1);
    }

    function test_RevertCreate_ZeroMember() public {
        address[] memory m = _members3();
        m[1] = address(0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.ZeroAddress.selector, address(0)));
        chit.createFund("x", C, m, DUR, 1);
    }

    function test_RevertCreate_DuplicateMember() public {
        address[] memory m = _members3();
        m[2] = alice;
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidMembers.selector, 3, alice));
        chit.createFund("x", C, m, DUR, 1);
    }

    // ───────────── joinFund ─────────────

    function test_Join_LocksExactDeposit() public {
        uint256 id = _create3(K);
        vm.expectEmit(true, true, false, true, address(chit));
        emit ChitFundV2.Joined(id, alice, K * C);
        _join(id, alice);

        assertTrue(chit.joined(id, alice));
        assertEq(chit.deposit(id, alice), K * C);
        assertEq(chit.depositOf(id, alice), K * C);
        assertEq(usdc.balanceOf(alice), INITIAL - K * C);
        assertEq(usdc.balanceOf(address(chit)), K * C);
        assertEq(chit.getFund(id).joinedCount, 1);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Forming));
    }

    function test_Join_LastJoinAutoStartsFund() public {
        uint256 id = _create3(K);
        _join(id, alice);
        _join(id, bob);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Forming));

        vm.expectEmit(true, true, false, true, address(chit));
        emit ChitFundV2.Joined(id, carol, K * C);
        vm.expectEmit(true, false, false, true, address(chit));
        emit ChitFundV2.FundStarted(id, block.timestamp + DUR);
        _join(id, carol);

        ChitFundV2.Fund memory f = chit.getFund(id);
        assertEq(uint8(f.state), uint8(ChitFundV2.FundState.Active));
        assertEq(f.currentRound, 1);
        assertEq(f.roundDeadline, block.timestamp + DUR);
        assertEq(f.joinedCount, 3);
        assertEq(usdc.balanceOf(address(chit)), 3 * K * C);
    }

    function test_Join_AllowedExactlyAtJoinDeadline() public {
        uint256 id = _create3(K);
        vm.warp(chit.getFund(id).joinDeadline);
        _join(id, alice);
        assertTrue(chit.joined(id, alice));
    }

    function test_RevertJoin_AfterJoinWindow() public {
        uint256 id = _create3(K);
        uint256 jd = chit.getFund(id).joinDeadline;
        vm.warp(jd + 1);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.JoinWindowClosed.selector, id, jd));
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_NotListed() public {
        uint256 id = _create3(K);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.NotMember.selector, id, outsider));
        vm.prank(outsider);
        chit.joinFund(id);
    }

    function test_RevertJoin_AlreadyJoined() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.AlreadyJoined.selector, id, alice));
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_InvalidFundId() public {
        _create3(K);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 0));
        vm.prank(alice);
        chit.joinFund(0);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 2));
        vm.prank(alice);
        chit.joinFund(2);
    }

    function test_RevertJoin_FundAlreadyActive() public {
        uint256 id = _start3(K);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotForming.selector, id, ChitFundV2.FundState.Active)
        );
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_FundCancelled() public {
        uint256 id = _create3(K);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotForming.selector, id, ChitFundV2.FundState.Cancelled)
        );
        vm.prank(alice);
        chit.joinFund(id);
    }

    function test_RevertJoin_NoAllowance_RollsBackState() public {
        uint256 id = _create3(K);
        vm.prank(alice);
        usdc.approve(address(chit), 0);
        vm.expectRevert();
        vm.prank(alice);
        chit.joinFund(id);
        assertFalse(chit.joined(id, alice));
        assertEq(chit.deposit(id, alice), 0);
        assertEq(chit.getFund(id).joinedCount, 0);
    }

    // ───────────── cancelFund ─────────────

    function test_Cancel_CreatorWhileForming() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.expectEmit(true, false, false, true, address(chit));
        emit ChitFundV2.FundCancelled(id);
        vm.prank(creator);
        chit.cancelFund(id);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Cancelled));
    }

    function test_Cancel_CreatorAfterJoinWindowToo() public {
        uint256 id = _create3(K);
        vm.warp(block.timestamp + 8 days);
        vm.prank(creator);
        chit.cancelFund(id);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Cancelled));
    }

    function test_Cancel_AnyoneAfterJoinWindow() public {
        uint256 id = _create3(K);
        uint256 jd = chit.getFund(id).joinDeadline;
        vm.warp(jd + 1);
        vm.prank(outsider);
        chit.cancelFund(id);
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Cancelled));
    }

    function test_RevertCancel_StrangerWithinWindow() public {
        uint256 id = _create3(K);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.CancellationNotAllowed.selector, id, outsider));
        vm.prank(outsider);
        chit.cancelFund(id);
        // listed members are strangers to cancel rights too
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.CancellationNotAllowed.selector, id, alice));
        vm.prank(alice);
        chit.cancelFund(id);
    }

    function test_RevertCancel_StrangerExactlyAtJoinDeadline() public {
        uint256 id = _create3(K);
        vm.warp(chit.getFund(id).joinDeadline);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.CancellationNotAllowed.selector, id, outsider));
        vm.prank(outsider);
        chit.cancelFund(id);
    }

    function test_RevertCancel_AlreadyActive() public {
        uint256 id = _start3(K);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotForming.selector, id, ChitFundV2.FundState.Active)
        );
        vm.prank(creator);
        chit.cancelFund(id);
    }

    function test_RevertCancel_Twice() public {
        uint256 id = _create3(K);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotForming.selector, id, ChitFundV2.FundState.Cancelled)
        );
        vm.prank(creator);
        chit.cancelFund(id);
    }

    function test_RevertCancel_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 5));
        chit.cancelFund(5);
    }

    // ───────────── withdrawDeposit ─────────────

    function test_WithdrawDeposit_AfterCancelRefundsJoinedMembers() public {
        uint256 id = _create3(K);
        _join(id, alice);
        _join(id, bob);
        vm.warp(block.timestamp + 8 days);
        chit.cancelFund(id);

        vm.expectEmit(true, true, false, true, address(chit));
        emit ChitFundV2.DepositWithdrawn(id, alice, K * C);
        vm.prank(alice);
        chit.withdrawDeposit(id);
        vm.prank(bob);
        chit.withdrawDeposit(id);

        assertEq(usdc.balanceOf(alice), INITIAL);
        assertEq(usdc.balanceOf(bob), INITIAL);
        assertEq(usdc.balanceOf(address(chit)), 0);
        assertEq(chit.deposit(id, alice), 0);
    }

    function test_RevertWithdrawDeposit_NeverJoinedMember() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.NotMember.selector, id, carol));
        vm.prank(carol);
        chit.withdrawDeposit(id);
    }

    function test_RevertWithdrawDeposit_Twice() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.prank(alice);
        chit.withdrawDeposit(id);
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.NothingToWithdraw.selector, id, alice));
        vm.prank(alice);
        chit.withdrawDeposit(id);
    }

    function test_RevertWithdrawDeposit_WhileForming() public {
        uint256 id = _create3(K);
        _join(id, alice);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotOver.selector, id, ChitFundV2.FundState.Forming)
        );
        vm.prank(alice);
        chit.withdrawDeposit(id);
    }

    function test_RevertWithdrawDeposit_WhileActive() public {
        uint256 id = _start3(K);
        vm.expectRevert(
            abi.encodeWithSelector(ChitFundV2.FundNotOver.selector, id, ChitFundV2.FundState.Active)
        );
        vm.prank(alice);
        chit.withdrawDeposit(id);
    }

    function test_RevertWithdrawDeposit_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 1));
        vm.prank(alice);
        chit.withdrawDeposit(1);
    }

    function test_WithdrawDeposit_CannotTakeAnotherMembersDeposit() public {
        uint256 id = _create3(K);
        _join(id, alice);
        _join(id, bob);
        vm.prank(creator);
        chit.cancelFund(id);
        vm.prank(bob);
        chit.withdrawDeposit(id);
        assertEq(chit.deposit(id, alice), K * C, "alice deposit untouched by bob");
        assertEq(usdc.balanceOf(address(chit)), K * C);
    }

    function test_ViewsOnUnknownIds() public view {
        assertFalse(chit.isRoundComplete(0));
        assertFalse(chit.isRoundComplete(77));
        assertEq(chit.getFund(77).creator, address(0));
    }

    function test_RevertRequiredDeposit_InvalidId() public {
        vm.expectRevert(abi.encodeWithSelector(ChitFundV2.InvalidFund.selector, 3));
        chit.requiredDeposit(3);
    }
}
