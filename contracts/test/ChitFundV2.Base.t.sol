// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ChitFundV2} from "../ChitFundV2.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";
import {ITestToken} from "../test-helpers/TestTokens.sol";

/// @dev Shared fixtures for all ChitFundV2 test categories. No test functions here.
abstract contract ChitFundV2TestBase is Test {
    ITestToken internal usdc;
    ChitFundV2 internal chit;

    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal dave = makeAddr("dave");
    address internal outsider = makeAddr("outsider");

    uint256 internal constant C = 100e6;
    uint256 internal constant DUR = 1 days;
    uint256 internal constant K = 2;
    uint256 internal constant INITIAL = 1_000_000e6;

    /// @dev Override to run the whole suite against a different token.
    function _deployToken() internal virtual returns (address) {
        return address(new MockERC20("Mock USDC", "mUSDC", 6));
    }

    function setUp() public virtual {
        usdc = ITestToken(_deployToken());
        chit = new ChitFundV2(address(usdc));
        _fund(alice);
        _fund(bob);
        _fund(carol);
        _fund(dave);
        _fund(outsider);
    }

    function _fund(address who) internal {
        usdc.mint(who, INITIAL);
        vm.prank(who);
        usdc.approve(address(chit), type(uint256).max);
    }

    function _members3() internal view returns (address[] memory m) {
        m = new address[](3);
        m[0] = alice;
        m[1] = bob;
        m[2] = carol;
    }

    /// @dev n distinct nonzero addresses, funded + approved.
    function _membersN(uint256 n) internal returns (address[] memory m) {
        m = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            m[i] = address(uint160(0x10000 + i));
            _fund(m[i]);
        }
    }

    function _create3(uint256 depositRounds) internal returns (uint256 id) {
        vm.prank(creator);
        id = chit.createFund("Circle", C, _members3(), DUR, depositRounds);
    }

    function _join(uint256 id, address who) internal {
        vm.prank(who);
        chit.joinFund(id);
    }

    function _joinAll3(uint256 id) internal {
        _join(id, alice);
        _join(id, bob);
        _join(id, carol);
    }

    /// @dev Creates a 3-member fund and joins everyone (fund becomes Active, round 1).
    function _start3(uint256 depositRounds) internal returns (uint256 id) {
        id = _create3(depositRounds);
        _joinAll3(id);
    }

    function _pay(uint256 id, address who) internal {
        vm.prank(who);
        chit.contribute(id);
    }

    function _payAll3(uint256 id) internal {
        _pay(id, alice);
        _pay(id, bob);
        _pay(id, carol);
    }

    function _deadline(uint256 id) internal view returns (uint256) {
        return chit.getFund(id).roundDeadline;
    }

    /// @dev Warp one second past the current round deadline and settle.
    function _warpAndSettle(uint256 id) internal {
        vm.warp(_deadline(id) + 1);
        chit.settleRound(id);
    }

    function _state(uint256 id) internal view returns (ChitFundV2.FundState) {
        return chit.getFund(id).state;
    }

    /// @dev Conservation accounting over funds 1..nFunds and the given actor set:
    ///      remaining deposits + unreleased round receipts + pending claims.
    function _accounted(uint256 nFunds, address[] memory actors) internal view returns (uint256 sum) {
        for (uint256 f = 1; f <= nFunds; f++) {
            uint256 rounds = chit.getFund(f).totalRounds;
            for (uint256 r = 1; r <= rounds; r++) {
                sum += chit.roundReceived(f, r);
            }
            for (uint256 i = 0; i < actors.length; i++) {
                sum += chit.deposit(f, actors[i]);
            }
        }
        for (uint256 i = 0; i < actors.length; i++) {
            sum += chit.pendingClaims(actors[i]);
        }
    }

    function _actors3() internal view returns (address[] memory a) {
        a = _members3();
    }
}
