// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ChitFundV2} from "../ChitFundV2.sol";
import {ChitFundV2TestBase} from "./ChitFundV2.Base.t.sol";

contract ChitFundV2FuzzTest is ChitFundV2TestBase {
    /// createFund accepts exactly: 2..20 members, C>0, 1<=K<=N, duration>=1h.
    function testFuzz_CreateFundValidation(uint256 n, uint256 k, uint256 dur, uint256 c) public {
        n = bound(n, 0, 25);
        k = bound(k, 0, 30);
        dur = bound(dur, 0, 2 days);
        c = bound(c, 0, 1e12);
        address[] memory m = _membersN(n);

        bool valid = n >= 2 && n <= 20 && c > 0 && k >= 1 && k <= n && dur >= 1 hours;
        if (!valid) vm.expectRevert();
        vm.prank(creator);
        uint256 id = chit.createFund("f", c, m, dur, k);
        if (valid) {
            ChitFundV2.Fund memory f = chit.getFund(id);
            assertEq(f.totalRounds, n);
            assertEq(f.depositRounds, k);
            assertEq(chit.requiredDeposit(id), k * c);
        }
    }

    function testFuzz_JoinLocksExactlyKTimesC(uint256 c, uint256 k) public {
        c = bound(c, 1, 1e11);
        k = bound(k, 1, 3);
        vm.prank(creator);
        uint256 id = chit.createFund("f", c, _members3(), DUR, k);
        _join(id, alice);
        assertEq(chit.deposit(id, alice), k * c);
        assertEq(usdc.balanceOf(address(chit)), k * c);
        assertEq(usdc.balanceOf(alice), INITIAL - k * c);
    }

    function testFuzz_SettleOnlyStrictlyAfterDeadline(uint256 dt) public {
        dt = bound(dt, 0, 2 * DUR);
        uint256 id = _start3(K);
        uint256 started = block.timestamp;
        vm.warp(started + dt);
        if (dt <= DUR) vm.expectRevert();
        chit.settleRound(id);
        if (dt > DUR) assertEq(chit.getFund(id).currentRound, 2);
    }

    function testFuzz_CancelAuthorization(address caller, uint256 dt) public {
        vm.assume(caller != creator);
        dt = bound(dt, 0, 14 days);
        uint256 id = _create3(K);
        uint256 jd = chit.getFund(id).joinDeadline;
        vm.warp(block.timestamp + dt);
        bool allowed = block.timestamp > jd;
        if (!allowed) vm.expectRevert();
        vm.prank(caller);
        chit.cancelFund(id);
        assertEq(uint8(_state(id)) == uint8(ChitFundV2.FundState.Cancelled), allowed);
    }

    /// 4 members, arbitrary payment pattern per round. An independent model predicts every pot,
    /// remaining deposit and final balance; conservation holds after every round.
    function testFuzz_FullCycleMatchesModelAndConserves(uint256 c, uint256 k, uint16 payMask) public {
        c = bound(c, 1, 1e9);
        k = bound(k, 1, 4);
        address[] memory m = _membersN(4);
        vm.prank(creator);
        uint256 id = chit.createFund("f", c, m, DUR, k);
        for (uint256 i = 0; i < 4; i++) _join(id, m[i]);

        uint256[4] memory dep;
        uint256[4] memory pend;
        for (uint256 i = 0; i < 4; i++) dep[i] = k * c;

        for (uint256 r = 0; r < 4; r++) {
            uint256 pot;
            for (uint256 i = 0; i < 4; i++) {
                if ((payMask >> (r * 4 + i)) & 1 == 1) {
                    _pay(id, m[i]);
                    pot += c;
                } else {
                    uint256 cover = dep[i] < c ? dep[i] : c;
                    dep[i] -= cover;
                    pot += cover;
                }
            }
            pend[r] += pot; // recipient of round r+1 is member r
            _warpAndSettle(id);

            assertEq(chit.pendingClaims(m[r]), pend[r], "pot");
            for (uint256 i = 0; i < 4; i++) assertEq(chit.deposit(id, m[i]), dep[i], "deposit");
            assertEq(usdc.balanceOf(address(chit)), _accounted(1, m), "conservation");
        }
        assertEq(uint8(_state(id)), uint8(ChitFundV2.FundState.Completed));

        for (uint256 i = 0; i < 4; i++) {
            vm.startPrank(m[i]);
            chit.claim();
            if (dep[i] > 0) chit.withdrawDeposit(id);
            vm.stopPrank();
        }
        assertEq(usdc.balanceOf(address(chit)), 0, "everything paid out");
    }
}
