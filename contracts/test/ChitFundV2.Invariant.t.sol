// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {ChitFundV2} from "../ChitFundV2.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

/// @dev Drives bounded random actions across two overlapping funds. Reverting calls are
///      swallowed (try/catch) so only state-changing sequences reach the invariants.
contract ChitFundV2Handler is Test {
    ChitFundV2 public chit;
    MockERC20 public usdc;
    address[] public actors;

    uint256 public constant C = 10e6;
    uint256 public constant DUR = 1 hours;
    uint256 public ghostIn;
    uint256 public ghostOut;
    uint256 public ghostDisbursedRounds;

    constructor(ChitFundV2 _chit, MockERC20 _usdc) {
        chit = _chit;
        usdc = _usdc;
        for (uint256 i = 0; i < 4; i++) {
            address a = address(uint160(0xA000 + i));
            actors.push(a);
            usdc.mint(a, 1_000_000e6);
            vm.prank(a);
            usdc.approve(address(chit), type(uint256).max);
        }
        // fund 1: four members, K=2; fund 2: last three members, K=3
        address[] memory m1 = new address[](4);
        for (uint256 i = 0; i < 4; i++) m1[i] = actors[i];
        chit.createFund("one", C, m1, DUR, 2);
        address[] memory m2 = new address[](3);
        for (uint256 i = 0; i < 3; i++) m2[i] = actors[i + 1];
        chit.createFund("two", C, m2, DUR, 3);
    }

    function actorsList() external view returns (address[] memory) {
        return actors;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function _fund(uint256 seed) internal pure returns (uint256) {
        return (seed % 2) + 1;
    }

    function join(uint256 a, uint256 f) external {
        address who = _actor(a);
        uint256 id = _fund(f);
        uint256 balBefore = usdc.balanceOf(address(chit));
        vm.prank(who);
        try chit.joinFund(id) {
            ghostIn += usdc.balanceOf(address(chit)) - balBefore;
        } catch {}
    }

    function contribute(uint256 a, uint256 f) external {
        address who = _actor(a);
        uint256 id = _fund(f);
        uint256 balBefore = usdc.balanceOf(address(chit));
        vm.prank(who);
        try chit.contribute(id) {
            ghostIn += usdc.balanceOf(address(chit)) - balBefore;
        } catch {}
    }

    function settle(uint256 f) external {
        uint256 id = _fund(f);
        ChitFundV2.Fund memory fund = chit.getFund(id);
        if (fund.state != ChitFundV2.FundState.Active) return;
        if (fund.roundDeadline + 1 > block.timestamp) vm.warp(fund.roundDeadline + 1);
        try chit.settleRound(id) {
            ghostDisbursedRounds++;
        } catch {}
    }

    function disburse(uint256 f) external {
        try chit.disburse(_fund(f)) {
            ghostDisbursedRounds++;
        } catch {}
    }

    function claim(uint256 a) external {
        address who = _actor(a);
        uint256 balBefore = usdc.balanceOf(address(chit));
        vm.prank(who);
        try chit.claim() {
            ghostOut += balBefore - usdc.balanceOf(address(chit));
        } catch {}
    }

    function withdrawDeposit(uint256 a, uint256 f) external {
        address who = _actor(a);
        uint256 balBefore = usdc.balanceOf(address(chit));
        vm.prank(who);
        try chit.withdrawDeposit(_fund(f)) {
            ghostOut += balBefore - usdc.balanceOf(address(chit));
        } catch {}
    }

    /// callers: the four members, or ((a/16) % 5 == 4) the creator (this handler)
    function cancel(uint256 a, uint256 f) external {
        // rare: keep most runs reaching the Active / Completed states
        if (a % 16 != 0) return;
        if ((a / 16) % 5 != 4) vm.prank(_actor(a / 16));
        try chit.cancelFund(_fund(f)) {} catch {}
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 0, 3 hours));
    }

}

contract ChitFundV2InvariantTest is Test {
    ChitFundV2 internal chit;
    MockERC20 internal usdc;
    ChitFundV2Handler internal handler;

    function setUp() public {
        usdc = new MockERC20("Mock USDC", "mUSDC", 6);
        chit = new ChitFundV2(address(usdc));
        handler = new ChitFundV2Handler(chit, usdc);
        targetContract(address(handler));
    }

    /// Contract USDC == unreleased deposits + unreleased round receipts + pending claims.
    function invariant_ConservationOfUsdc() public view {
        address[] memory actors = handler.actorsList();
        uint256 accounted;
        for (uint256 f = 1; f <= 2; f++) {
            uint256 rounds = chit.getFund(f).totalRounds;
            for (uint256 r = 1; r <= rounds; r++) accounted += chit.roundReceived(f, r);
            for (uint256 i = 0; i < actors.length; i++) accounted += chit.deposit(f, actors[i]);
        }
        for (uint256 i = 0; i < actors.length; i++) accounted += chit.pendingClaims(actors[i]);
        assertEq(usdc.balanceOf(address(chit)), accounted);
    }

    /// Token flow bookkeeping: balance == everything that came in minus everything that went out.
    function invariant_BalanceEqualsInMinusOut() public view {
        assertEq(usdc.balanceOf(address(chit)), handler.ghostIn() - handler.ghostOut());
    }

    /// S5: a fund never moves past its last round, and Completed funds sit at round N.
    function invariant_RoundNeverExceedsTotal() public view {
        for (uint256 f = 1; f <= 2; f++) {
            ChitFundV2.Fund memory fund = chit.getFund(f);
            assertLe(fund.currentRound, fund.totalRounds);
            if (fund.state == ChitFundV2.FundState.Completed) assertEq(fund.currentRound, fund.totalRounds);
            if (fund.state == ChitFundV2.FundState.Forming || fund.state == ChitFundV2.FundState.Cancelled) {
                assertEq(fund.currentRound, 0);
            }
        }
    }

    /// Coverage sanity: sequences must actually reach disbursements (logged with -vv).
    function invariant_zzCoverageLog() public view {
        console2.log("rounds disbursed", handler.ghostDisbursedRounds());
        console2.log("ghostIn", handler.ghostIn());
        console2.log("ghostOut", handler.ghostOut());
    }

    /// Deposits are never negative-by-wrap and never exceed what a join locks.
    function invariant_DepositNeverExceedsJoinAmount() public view {
        address[] memory actors = handler.actorsList();
        for (uint256 f = 1; f <= 2; f++) {
            uint256 cap = chit.requiredDeposit(f);
            for (uint256 i = 0; i < actors.length; i++) assertLe(chit.deposit(f, actors[i]), cap);
        }
    }
}
