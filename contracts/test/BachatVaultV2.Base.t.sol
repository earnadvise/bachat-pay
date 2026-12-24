// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BachatVaultV2} from "../BachatVaultV2.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";
import {ITestToken} from "../test-helpers/TestTokens.sol";

/// @dev Shared fixtures for BachatVaultV2 tests. No test functions here.
abstract contract BachatVaultV2TestBase is Test {
    ITestToken internal usdc;
    BachatVaultV2 internal vault;

    address internal feeRecipient = makeAddr("feeRecipient");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    uint256 internal constant INITIAL = 1_000_000e6;
    uint256 internal constant AMOUNT = 1_000e6;

    function _deployToken() internal virtual returns (address) {
        return address(new MockERC20("Mock USDC", "mUSDC", 6));
    }

    function setUp() public virtual {
        usdc = ITestToken(_deployToken());
        vault = new BachatVaultV2(address(usdc), feeRecipient);
        _fund(alice);
        _fund(bob);
        _fund(carol);
    }

    function _fund(address who) internal {
        usdc.mint(who, INITIAL);
        vm.prank(who);
        usdc.approve(address(vault), type(uint256).max);
    }

    function _create(address who, uint256 target, uint256 unlock) internal returns (uint256 id) {
        vm.prank(who);
        id = vault.createVault("goal", target, unlock);
    }

    function _deposit(address who, uint256 id, uint256 amount) internal {
        vm.prank(who);
        vault.deposit(id, amount);
    }

    function _withdraw(address who, uint256 id) internal {
        vm.prank(who);
        vault.withdraw(id);
    }
}
