// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BachatVaultV2} from "../BachatVaultV2.sol";
import {MockERC20} from "../test-helpers/MockERC20.sol";

contract BachatVaultV2Handler is Test {
    BachatVaultV2 public vault;
    MockERC20 public usdc;
    address public feeRecipient;
    address[] public actors;

    uint256 public ghostFeesAccrued;
    uint256 public ghostFeesClaimed;
    uint256 public ghostWithdrawals;

    constructor(BachatVaultV2 _vault, MockERC20 _usdc, address _feeRecipient) {
        vault = _vault;
        usdc = _usdc;
        feeRecipient = _feeRecipient;
        for (uint256 i = 0; i < 3; i++) {
            address a = address(uint160(0xB000 + i));
            actors.push(a);
            usdc.mint(a, 1e15);
            vm.prank(a);
            usdc.approve(address(vault), type(uint256).max);
        }
    }

    function _actor(uint256 s) internal view returns (address) {
        return actors[s % actors.length];
    }

    function create(uint256 a, uint256 target, uint256 unlockOffset) external {
        target = bound(target, 0, 5e9);
        unlockOffset = bound(unlockOffset, 0, 30 days);
        uint256 unlock = unlockOffset == 0 ? 0 : block.timestamp + unlockOffset;
        vm.prank(_actor(a));
        vault.createVault("g", target, unlock);
    }

    function deposit(uint256 a, uint256 id, uint256 amount) external {
        uint256 n = vault.totalVaults();
        if (n == 0) return;
        id = bound(id, 1, n);
        amount = bound(amount, 1, 1e9);
        vm.prank(_actor(a));
        try vault.deposit(id, amount) {} catch {}
    }

    function withdraw(uint256 id) external {
        uint256 n = vault.totalVaults();
        if (n == 0) return;
        id = bound(id, 1, n);
        BachatVaultV2.Vault memory v = vault.getVault(id);
        if (v.withdrawn) return;
        (uint256 payout, uint256 fee,) = vault.previewWithdraw(id);
        assertEq(payout + fee, v.balance, "S2 payout + fee == balance");
        uint256 ownerBefore = usdc.balanceOf(v.owner);
        vm.prank(v.owner);
        vault.withdraw(id);
        assertEq(usdc.balanceOf(v.owner) - ownerBefore, payout);
        ghostFeesAccrued += fee;
        ghostWithdrawals++;
    }

    function claimFees() external {
        uint256 pending = vault.accruedFees();
        vm.prank(feeRecipient);
        try vault.claimFees() {
            ghostFeesClaimed += pending;
        } catch {}
    }

    function warp(uint256 dt) external {
        vm.warp(block.timestamp + bound(dt, 0, 10 days));
    }
}

contract BachatVaultV2InvariantTest is Test {
    BachatVaultV2 internal vault;
    MockERC20 internal usdc;
    BachatVaultV2Handler internal handler;
    address internal feeRecipient = makeAddr("feeRecipient");

    function setUp() public {
        usdc = new MockERC20("Mock USDC", "mUSDC", 6);
        vault = new BachatVaultV2(address(usdc), feeRecipient);
        handler = new BachatVaultV2Handler(vault, usdc, feeRecipient);
        targetContract(address(handler));
    }

    /// S5 (tight form): contract USDC == open vault balances + accrued fees.
    function invariant_ContractBalanceEqualsOpenBalancesPlusFees() public view {
        uint256 open;
        for (uint256 id = 1; id <= vault.totalVaults(); id++) {
            BachatVaultV2.Vault memory v = vault.getVault(id);
            if (!v.withdrawn) open += v.balance;
            else assertEq(v.balance, 0, "withdrawn vaults hold nothing");
        }
        assertEq(usdc.balanceOf(address(vault)), open + vault.accruedFees());
        assertGe(usdc.balanceOf(address(vault)), open + vault.accruedFees());
    }

    /// Fees are only ever created by withdrawals and only ever leave through claimFees.
    function invariant_FeeLedger() public view {
        assertEq(vault.accruedFees(), handler.ghostFeesAccrued() - handler.ghostFeesClaimed());
        assertEq(usdc.balanceOf(feeRecipient), handler.ghostFeesClaimed());
    }
}
