// SPDX-License-Identifier: MIT
pragma solidity >=0.4.16 >=0.6.2 ^0.8.20;

// node_modules/@openzeppelin/contracts/utils/introspection/IERC165.sol

// OpenZeppelin Contracts (last updated v5.4.0) (utils/introspection/IERC165.sol)

/**
 * @dev Interface of the ERC-165 standard, as defined in the
 * https://eips.ethereum.org/EIPS/eip-165[ERC].
 *
 * Implementers can declare support of contract interfaces, which can then be
 * queried by others ({ERC165Checker}).
 *
 * For an implementation, see {ERC165}.
 */
interface IERC165 {
    /**
     * @dev Returns true if this contract implements the interface defined by
     * `interfaceId`. See the corresponding
     * https://eips.ethereum.org/EIPS/eip-165#how-interfaces-are-identified[ERC section]
     * to learn more about how these ids are created.
     *
     * This function call must use less than 30 000 gas.
     */
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

// node_modules/@openzeppelin/contracts/token/ERC20/IERC20.sol

// OpenZeppelin Contracts (last updated v5.4.0) (token/ERC20/IERC20.sol)

/**
 * @dev Interface of the ERC-20 standard as defined in the ERC.
 */
interface IERC20 {
    /**
     * @dev Emitted when `value` tokens are moved from one account (`from`) to
     * another (`to`).
     *
     * Note that `value` may be zero.
     */
    event Transfer(address indexed from, address indexed to, uint256 value);

    /**
     * @dev Emitted when the allowance of a `spender` for an `owner` is set by
     * a call to {approve}. `value` is the new allowance.
     */
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev Returns the value of tokens in existence.
     */
    function totalSupply() external view returns (uint256);

    /**
     * @dev Returns the value of tokens owned by `account`.
     */
    function balanceOf(address account) external view returns (uint256);

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transfer(address to, uint256 value) external returns (bool);

    /**
     * @dev Returns the remaining number of tokens that `spender` will be
     * allowed to spend on behalf of `owner` through {transferFrom}. This is
     * zero by default.
     *
     * This value changes when {approve} or {transferFrom} are called.
     */
    function allowance(address owner, address spender) external view returns (uint256);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * IMPORTANT: Beware that changing an allowance with this method brings the risk
     * that someone may use both the old and the new allowance by unfortunate
     * transaction ordering. One possible solution to mitigate this race
     * condition is to first reduce the spender's allowance to 0 and set the
     * desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     *
     * Emits an {Approval} event.
     */
    function approve(address spender, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the
     * allowance mechanism. `value` is then deducted from the caller's
     * allowance.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

// node_modules/@openzeppelin/contracts/utils/StorageSlot.sol

// OpenZeppelin Contracts (last updated v5.1.0) (utils/StorageSlot.sol)
// This file was procedurally generated from scripts/generate/templates/StorageSlot.js.

/**
 * @dev Library for reading and writing primitive types to specific storage slots.
 *
 * Storage slots are often used to avoid storage conflict when dealing with upgradeable contracts.
 * This library helps with reading and writing to such slots without the need for inline assembly.
 *
 * The functions in this library return Slot structs that contain a `value` member that can be used to read or write.
 *
 * Example usage to set ERC-1967 implementation slot:
 * ```solidity
 * contract ERC1967 {
 *     // Define the slot. Alternatively, use the SlotDerivation library to derive the slot.
 *     bytes32 internal constant _IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
 *
 *     function _getImplementation() internal view returns (address) {
 *         return StorageSlot.getAddressSlot(_IMPLEMENTATION_SLOT).value;
 *     }
 *
 *     function _setImplementation(address newImplementation) internal {
 *         require(newImplementation.code.length > 0);
 *         StorageSlot.getAddressSlot(_IMPLEMENTATION_SLOT).value = newImplementation;
 *     }
 * }
 * ```
 *
 * TIP: Consider using this library along with {SlotDerivation}.
 */
library StorageSlot {
    struct AddressSlot {
        address value;
    }

    struct BooleanSlot {
        bool value;
    }

    struct Bytes32Slot {
        bytes32 value;
    }

    struct Uint256Slot {
        uint256 value;
    }

    struct Int256Slot {
        int256 value;
    }

    struct StringSlot {
        string value;
    }

    struct BytesSlot {
        bytes value;
    }

    /**
     * @dev Returns an `AddressSlot` with member `value` located at `slot`.
     */
    function getAddressSlot(bytes32 slot) internal pure returns (AddressSlot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns a `BooleanSlot` with member `value` located at `slot`.
     */
    function getBooleanSlot(bytes32 slot) internal pure returns (BooleanSlot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns a `Bytes32Slot` with member `value` located at `slot`.
     */
    function getBytes32Slot(bytes32 slot) internal pure returns (Bytes32Slot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns a `Uint256Slot` with member `value` located at `slot`.
     */
    function getUint256Slot(bytes32 slot) internal pure returns (Uint256Slot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns a `Int256Slot` with member `value` located at `slot`.
     */
    function getInt256Slot(bytes32 slot) internal pure returns (Int256Slot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns a `StringSlot` with member `value` located at `slot`.
     */
    function getStringSlot(bytes32 slot) internal pure returns (StringSlot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `StringSlot` representation of the string storage pointer `store`.
     */
    function getStringSlot(string storage store) internal pure returns (StringSlot storage r) {
        assembly ("memory-safe") {
            r.slot := store.slot
        }
    }

    /**
     * @dev Returns a `BytesSlot` with member `value` located at `slot`.
     */
    function getBytesSlot(bytes32 slot) internal pure returns (BytesSlot storage r) {
        assembly ("memory-safe") {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `BytesSlot` representation of the bytes storage pointer `store`.
     */
    function getBytesSlot(bytes storage store) internal pure returns (BytesSlot storage r) {
        assembly ("memory-safe") {
            r.slot := store.slot
        }
    }
}

// node_modules/@openzeppelin/contracts/interfaces/IERC165.sol

// OpenZeppelin Contracts (last updated v5.4.0) (interfaces/IERC165.sol)

// node_modules/@openzeppelin/contracts/interfaces/IERC20.sol

// OpenZeppelin Contracts (last updated v5.4.0) (interfaces/IERC20.sol)

// node_modules/@openzeppelin/contracts/utils/ReentrancyGuard.sol

// OpenZeppelin Contracts (last updated v5.5.0) (utils/ReentrancyGuard.sol)

/**
 * @dev Contract module that helps prevent reentrant calls to a function.
 *
 * Inheriting from `ReentrancyGuard` will make the {nonReentrant} modifier
 * available, which can be applied to functions to make sure there are no nested
 * (reentrant) calls to them.
 *
 * Note that because there is a single `nonReentrant` guard, functions marked as
 * `nonReentrant` may not call one another. This can be worked around by making
 * those functions `private`, and then adding `external` `nonReentrant` entry
 * points to them.
 *
 * TIP: If EIP-1153 (transient storage) is available on the chain you're deploying at,
 * consider using {ReentrancyGuardTransient} instead.
 *
 * TIP: If you would like to learn more about reentrancy and alternative ways
 * to protect against it, check out our blog post
 * https://blog.openzeppelin.com/reentrancy-after-istanbul/[Reentrancy After Istanbul].
 *
 * IMPORTANT: Deprecated. This storage-based reentrancy guard will be removed and replaced
 * by the {ReentrancyGuardTransient} variant in v6.0.
 *
 * @custom:stateless
 */
abstract contract ReentrancyGuard {
    using StorageSlot for bytes32;

    // keccak256(abi.encode(uint256(keccak256("openzeppelin.storage.ReentrancyGuard")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant REENTRANCY_GUARD_STORAGE =
        0x9b779b17422d0df92223018b32b4d1fa46e071723d6817e2486d003becc55f00;

    // Booleans are more expensive than uint256 or any type that takes up a full
    // word because each write operation emits an extra SLOAD to first read the
    // slot's contents, replace the bits taken up by the boolean, and then write
    // back. This is the compiler's defense against contract upgrades and
    // pointer aliasing, and it cannot be disabled.

    // The values being non-zero value makes deployment a bit more expensive,
    // but in exchange the refund on every call to nonReentrant will be lower in
    // amount. Since refunds are capped to a percentage of the total
    // transaction's gas, it is best to keep them low in cases like this one, to
    // increase the likelihood of the full refund coming into effect.
    uint256 private constant NOT_ENTERED = 1;
    uint256 private constant ENTERED = 2;

    /**
     * @dev Unauthorized reentrant call.
     */
    error ReentrancyGuardReentrantCall();

    constructor() {
        _reentrancyGuardStorageSlot().getUint256Slot().value = NOT_ENTERED;
    }

    /**
     * @dev Prevents a contract from calling itself, directly or indirectly.
     * Calling a `nonReentrant` function from another `nonReentrant`
     * function is not supported. It is possible to prevent this from happening
     * by making the `nonReentrant` function external, and making it call a
     * `private` function that does the actual work.
     */
    modifier nonReentrant() {
        _nonReentrantBefore();
        _;
        _nonReentrantAfter();
    }

    /**
     * @dev A `view` only version of {nonReentrant}. Use to block view functions
     * from being called, preventing reading from inconsistent contract state.
     *
     * CAUTION: This is a "view" modifier and does not change the reentrancy
     * status. Use it only on view functions. For payable or non-payable functions,
     * use the standard {nonReentrant} modifier instead.
     */
    modifier nonReentrantView() {
        _nonReentrantBeforeView();
        _;
    }

    function _nonReentrantBeforeView() private view {
        if (_reentrancyGuardEntered()) {
            revert ReentrancyGuardReentrantCall();
        }
    }

    function _nonReentrantBefore() private {
        // On the first call to nonReentrant, _status will be NOT_ENTERED
        _nonReentrantBeforeView();

        // Any calls to nonReentrant after this point will fail
        _reentrancyGuardStorageSlot().getUint256Slot().value = ENTERED;
    }

    function _nonReentrantAfter() private {
        // By storing the original value once again, a refund is triggered (see
        // https://eips.ethereum.org/EIPS/eip-2200)
        _reentrancyGuardStorageSlot().getUint256Slot().value = NOT_ENTERED;
    }

    /**
     * @dev Returns true if the reentrancy guard is currently set to "entered", which indicates there is a
     * `nonReentrant` function in the call stack.
     */
    function _reentrancyGuardEntered() internal view returns (bool) {
        return _reentrancyGuardStorageSlot().getUint256Slot().value == ENTERED;
    }

    function _reentrancyGuardStorageSlot() internal pure virtual returns (bytes32) {
        return REENTRANCY_GUARD_STORAGE;
    }
}

// node_modules/@openzeppelin/contracts/interfaces/IERC1363.sol

// OpenZeppelin Contracts (last updated v5.4.0) (interfaces/IERC1363.sol)

/**
 * @title IERC1363
 * @dev Interface of the ERC-1363 standard as defined in the https://eips.ethereum.org/EIPS/eip-1363[ERC-1363].
 *
 * Defines an extension interface for ERC-20 tokens that supports executing code on a recipient contract
 * after `transfer` or `transferFrom`, or code on a spender contract after `approve`, in a single transaction.
 */
interface IERC1363 is IERC20, IERC165 {
    /*
     * Note: the ERC-165 identifier for this interface is 0xb0202a11.
     * 0xb0202a11 ===
     *   bytes4(keccak256('transferAndCall(address,uint256)')) ^
     *   bytes4(keccak256('transferAndCall(address,uint256,bytes)')) ^
     *   bytes4(keccak256('transferFromAndCall(address,address,uint256)')) ^
     *   bytes4(keccak256('transferFromAndCall(address,address,uint256,bytes)')) ^
     *   bytes4(keccak256('approveAndCall(address,uint256)')) ^
     *   bytes4(keccak256('approveAndCall(address,uint256,bytes)'))
     */

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferAndCall(address to, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @param data Additional data with no specified format, sent in call to `to`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferAndCall(address to, uint256 value, bytes calldata data) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the allowance mechanism
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param from The address which you want to send tokens from.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferFromAndCall(address from, address to, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the allowance mechanism
     * and then calls {IERC1363Receiver-onTransferReceived} on `to`.
     * @param from The address which you want to send tokens from.
     * @param to The address which you want to transfer to.
     * @param value The amount of tokens to be transferred.
     * @param data Additional data with no specified format, sent in call to `to`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function transferFromAndCall(address from, address to, uint256 value, bytes calldata data) external returns (bool);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens and then calls {IERC1363Spender-onApprovalReceived} on `spender`.
     * @param spender The address which will spend the funds.
     * @param value The amount of tokens to be spent.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function approveAndCall(address spender, uint256 value) external returns (bool);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens and then calls {IERC1363Spender-onApprovalReceived} on `spender`.
     * @param spender The address which will spend the funds.
     * @param value The amount of tokens to be spent.
     * @param data Additional data with no specified format, sent in call to `spender`.
     * @return A boolean value indicating whether the operation succeeded unless throwing.
     */
    function approveAndCall(address spender, uint256 value, bytes calldata data) external returns (bool);
}

// node_modules/@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol

// OpenZeppelin Contracts (last updated v5.5.0) (token/ERC20/utils/SafeERC20.sol)

/**
 * @title SafeERC20
 * @dev Wrappers around ERC-20 operations that throw on failure (when the token
 * contract returns false). Tokens that return no value (and instead revert or
 * throw on failure) are also supported, non-reverting calls are assumed to be
 * successful.
 * To use this library you can add a `using SafeERC20 for IERC20;` statement to your contract,
 * which allows you to call the safe operations as `token.safeTransfer(...)`, etc.
 */
library SafeERC20 {
    /**
     * @dev An operation with an ERC-20 token failed.
     */
    error SafeERC20FailedOperation(address token);

    /**
     * @dev Indicates a failed `decreaseAllowance` request.
     */
    error SafeERC20FailedDecreaseAllowance(address spender, uint256 currentAllowance, uint256 requestedDecrease);

    /**
     * @dev Transfer `value` amount of `token` from the calling contract to `to`. If `token` returns no value,
     * non-reverting calls are assumed to be successful.
     */
    function safeTransfer(IERC20 token, address to, uint256 value) internal {
        if (!_safeTransfer(token, to, value, true)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Transfer `value` amount of `token` from `from` to `to`, spending the approval given by `from` to the
     * calling contract. If `token` returns no value, non-reverting calls are assumed to be successful.
     */
    function safeTransferFrom(IERC20 token, address from, address to, uint256 value) internal {
        if (!_safeTransferFrom(token, from, to, value, true)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Variant of {safeTransfer} that returns a bool instead of reverting if the operation is not successful.
     */
    function trySafeTransfer(IERC20 token, address to, uint256 value) internal returns (bool) {
        return _safeTransfer(token, to, value, false);
    }

    /**
     * @dev Variant of {safeTransferFrom} that returns a bool instead of reverting if the operation is not successful.
     */
    function trySafeTransferFrom(IERC20 token, address from, address to, uint256 value) internal returns (bool) {
        return _safeTransferFrom(token, from, to, value, false);
    }

    /**
     * @dev Increase the calling contract's allowance toward `spender` by `value`. If `token` returns no value,
     * non-reverting calls are assumed to be successful.
     *
     * IMPORTANT: If the token implements ERC-7674 (ERC-20 with temporary allowance), and if the "client"
     * smart contract uses ERC-7674 to set temporary allowances, then the "client" smart contract should avoid using
     * this function. Performing a {safeIncreaseAllowance} or {safeDecreaseAllowance} operation on a token contract
     * that has a non-zero temporary allowance (for that particular owner-spender) will result in unexpected behavior.
     */
    function safeIncreaseAllowance(IERC20 token, address spender, uint256 value) internal {
        uint256 oldAllowance = token.allowance(address(this), spender);
        forceApprove(token, spender, oldAllowance + value);
    }

    /**
     * @dev Decrease the calling contract's allowance toward `spender` by `requestedDecrease`. If `token` returns no
     * value, non-reverting calls are assumed to be successful.
     *
     * IMPORTANT: If the token implements ERC-7674 (ERC-20 with temporary allowance), and if the "client"
     * smart contract uses ERC-7674 to set temporary allowances, then the "client" smart contract should avoid using
     * this function. Performing a {safeIncreaseAllowance} or {safeDecreaseAllowance} operation on a token contract
     * that has a non-zero temporary allowance (for that particular owner-spender) will result in unexpected behavior.
     */
    function safeDecreaseAllowance(IERC20 token, address spender, uint256 requestedDecrease) internal {
        unchecked {
            uint256 currentAllowance = token.allowance(address(this), spender);
            if (currentAllowance < requestedDecrease) {
                revert SafeERC20FailedDecreaseAllowance(spender, currentAllowance, requestedDecrease);
            }
            forceApprove(token, spender, currentAllowance - requestedDecrease);
        }
    }

    /**
     * @dev Set the calling contract's allowance toward `spender` to `value`. If `token` returns no value,
     * non-reverting calls are assumed to be successful. Meant to be used with tokens that require the approval
     * to be set to zero before setting it to a non-zero value, such as USDT.
     *
     * NOTE: If the token implements ERC-7674, this function will not modify any temporary allowance. This function
     * only sets the "standard" allowance. Any temporary allowance will remain active, in addition to the value being
     * set here.
     */
    function forceApprove(IERC20 token, address spender, uint256 value) internal {
        if (!_safeApprove(token, spender, value, false)) {
            if (!_safeApprove(token, spender, 0, true)) revert SafeERC20FailedOperation(address(token));
            if (!_safeApprove(token, spender, value, true)) revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Performs an {ERC1363} transferAndCall, with a fallback to the simple {ERC20} transfer if the target has no
     * code. This can be used to implement an {ERC721}-like safe transfer that relies on {ERC1363} checks when
     * targeting contracts.
     *
     * Reverts if the returned value is other than `true`.
     */
    function transferAndCallRelaxed(IERC1363 token, address to, uint256 value, bytes memory data) internal {
        if (to.code.length == 0) {
            safeTransfer(token, to, value);
        } else if (!token.transferAndCall(to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Performs an {ERC1363} transferFromAndCall, with a fallback to the simple {ERC20} transferFrom if the target
     * has no code. This can be used to implement an {ERC721}-like safe transfer that relies on {ERC1363} checks when
     * targeting contracts.
     *
     * Reverts if the returned value is other than `true`.
     */
    function transferFromAndCallRelaxed(
        IERC1363 token,
        address from,
        address to,
        uint256 value,
        bytes memory data
    ) internal {
        if (to.code.length == 0) {
            safeTransferFrom(token, from, to, value);
        } else if (!token.transferFromAndCall(from, to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Performs an {ERC1363} approveAndCall, with a fallback to the simple {ERC20} approve if the target has no
     * code. This can be used to implement an {ERC721}-like safe transfer that rely on {ERC1363} checks when
     * targeting contracts.
     *
     * NOTE: When the recipient address (`to`) has no code (i.e. is an EOA), this function behaves as {forceApprove}.
     * Oppositely, when the recipient address (`to`) has code, this function only attempts to call {ERC1363-approveAndCall}
     * once without retrying, and relies on the returned value to be true.
     *
     * Reverts if the returned value is other than `true`.
     */
    function approveAndCallRelaxed(IERC1363 token, address to, uint256 value, bytes memory data) internal {
        if (to.code.length == 0) {
            forceApprove(token, to, value);
        } else if (!token.approveAndCall(to, value, data)) {
            revert SafeERC20FailedOperation(address(token));
        }
    }

    /**
     * @dev Imitates a Solidity `token.transfer(to, value)` call, relaxing the requirement on the return value: the
     * return value is optional (but if data is returned, it must not be false).
     *
     * @param token The token targeted by the call.
     * @param to The recipient of the tokens
     * @param value The amount of token to transfer
     * @param bubble Behavior switch if the transfer call reverts: bubble the revert reason or return a false boolean.
     */
    function _safeTransfer(IERC20 token, address to, uint256 value, bool bubble) private returns (bool success) {
        bytes4 selector = IERC20.transfer.selector;

        assembly ("memory-safe") {
            let fmp := mload(0x40)
            mstore(0x00, selector)
            mstore(0x04, and(to, shr(96, not(0))))
            mstore(0x24, value)
            success := call(gas(), token, 0, 0x00, 0x44, 0x00, 0x20)
            // if call success and return is true, all is good.
            // otherwise (not success or return is not true), we need to perform further checks
            if iszero(and(success, eq(mload(0x00), 1))) {
                // if the call was a failure and bubble is enabled, bubble the error
                if and(iszero(success), bubble) {
                    returndatacopy(fmp, 0x00, returndatasize())
                    revert(fmp, returndatasize())
                }
                // if the return value is not true, then the call is only successful if:
                // - the token address has code
                // - the returndata is empty
                success := and(success, and(iszero(returndatasize()), gt(extcodesize(token), 0)))
            }
            mstore(0x40, fmp)
        }
    }

    /**
     * @dev Imitates a Solidity `token.transferFrom(from, to, value)` call, relaxing the requirement on the return
     * value: the return value is optional (but if data is returned, it must not be false).
     *
     * @param token The token targeted by the call.
     * @param from The sender of the tokens
     * @param to The recipient of the tokens
     * @param value The amount of token to transfer
     * @param bubble Behavior switch if the transfer call reverts: bubble the revert reason or return a false boolean.
     */
    function _safeTransferFrom(
        IERC20 token,
        address from,
        address to,
        uint256 value,
        bool bubble
    ) private returns (bool success) {
        bytes4 selector = IERC20.transferFrom.selector;

        assembly ("memory-safe") {
            let fmp := mload(0x40)
            mstore(0x00, selector)
            mstore(0x04, and(from, shr(96, not(0))))
            mstore(0x24, and(to, shr(96, not(0))))
            mstore(0x44, value)
            success := call(gas(), token, 0, 0x00, 0x64, 0x00, 0x20)
            // if call success and return is true, all is good.
            // otherwise (not success or return is not true), we need to perform further checks
            if iszero(and(success, eq(mload(0x00), 1))) {
                // if the call was a failure and bubble is enabled, bubble the error
                if and(iszero(success), bubble) {
                    returndatacopy(fmp, 0x00, returndatasize())
                    revert(fmp, returndatasize())
                }
                // if the return value is not true, then the call is only successful if:
                // - the token address has code
                // - the returndata is empty
                success := and(success, and(iszero(returndatasize()), gt(extcodesize(token), 0)))
            }
            mstore(0x40, fmp)
            mstore(0x60, 0)
        }
    }

    /**
     * @dev Imitates a Solidity `token.approve(spender, value)` call, relaxing the requirement on the return value:
     * the return value is optional (but if data is returned, it must not be false).
     *
     * @param token The token targeted by the call.
     * @param spender The spender of the tokens
     * @param value The amount of token to transfer
     * @param bubble Behavior switch if the transfer call reverts: bubble the revert reason or return a false boolean.
     */
    function _safeApprove(IERC20 token, address spender, uint256 value, bool bubble) private returns (bool success) {
        bytes4 selector = IERC20.approve.selector;

        assembly ("memory-safe") {
            let fmp := mload(0x40)
            mstore(0x00, selector)
            mstore(0x04, and(spender, shr(96, not(0))))
            mstore(0x24, value)
            success := call(gas(), token, 0, 0x00, 0x44, 0x00, 0x20)
            // if call success and return is true, all is good.
            // otherwise (not success or return is not true), we need to perform further checks
            if iszero(and(success, eq(mload(0x00), 1))) {
                // if the call was a failure and bubble is enabled, bubble the error
                if and(iszero(success), bubble) {
                    returndatacopy(fmp, 0x00, returndatasize())
                    revert(fmp, returndatasize())
                }
                // if the return value is not true, then the call is only successful if:
                // - the token address has code
                // - the returndata is empty
                success := and(success, and(iszero(returndatasize()), gt(extcodesize(token), 0)))
            }
            mstore(0x40, fmp)
        }
    }
}

// contracts/ChitFundV2.sol

/// @title ChitFundV2
/// @notice Fixed-order USDC savings funds with deposits covering missed installments.
/// @dev All amounts are in USDC base units (6 decimals). There is no privileged role.
///      Deposits smaller than future dues do not guarantee full pots. Only standard,
///      exact-transfer USDC is supported; no native-currency payment path exists.
/// @dev USDC's issuer can block an address. If this contract address is blocked,
///      transfers out fail, so claims, deposit refunds and withdrawals requiring
///      those transfers cannot complete until the issuer lifts the block. Failed
///      transfers roll back accounting safely; nothing can bypass an issuer-level
///      freeze. There is intentionally no admin or circuit breaker.
contract ChitFundV2 is ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice ERC-20 USDC address, fixed at construction.
    address public immutable usdcToken;
    /// @notice Number of funds created; fund IDs start at one.
    uint256 public totalFunds;
    /// @notice Maximum roster size and number of rounds.
    uint256 public constant MAX_MEMBERS = 20;
    /// @notice Minimum duration of each round.
    uint256 public constant MIN_ROUND_DURATION = 1 hours;
    /// @notice Time allowed for every listed member to join.
    uint256 public constant JOIN_WINDOW = 7 days;

    enum FundState {
        Forming,
        Active,
        Completed,
        Cancelled
    }

    struct Fund {
        address creator;
        string name;
        uint256 installment;
        uint256 depositRounds;
        uint256 currentRound;
        uint256 totalRounds;
        uint256 roundDuration;
        uint256 roundDeadline;
        uint256 joinDeadline;
        uint256 joinedCount;
        FundState state;
        address[] members;
    }

    mapping(uint256 => Fund) internal _funds;
    /// @notice Remaining refundable deposit for a member of a fund.
    mapping(uint256 => mapping(address => uint256)) public deposit;
    /// @notice Whether a listed member has locked their joining deposit.
    mapping(uint256 => mapping(address => bool)) public joined;
    mapping(uint256 => mapping(uint256 => mapping(address => bool))) internal _paid;
    mapping(uint256 => mapping(uint256 => bool)) internal _disbursed;
    /// @notice Unreleased receipts for a round; zeroed when moved to pending claims.
    mapping(uint256 => mapping(uint256 => uint256)) public roundReceived;
    /// @notice Aggregate unclaimed pot proceeds belonging to an address.
    mapping(address => uint256) public pendingClaims;

    event FundCreated(
        uint256 indexed fundId,
        address indexed creator,
        string name,
        uint256 contributionAmount,
        uint256 totalRounds
    );
    event Joined(uint256 indexed fundId, address indexed member, uint256 amount);
    event FundStarted(uint256 indexed fundId, uint256 roundDeadline);
    event Contributed(uint256 indexed fundId, uint256 indexed round, address indexed member, uint256 amount);
    event DepositCovered(uint256 indexed fundId, uint256 indexed round, address indexed member, uint256 amount);
    event Disbursed(uint256 indexed fundId, uint256 indexed round, address indexed recipient, uint256 amount);
    event FundCompleted(uint256 indexed fundId);
    event Claimed(address indexed member, uint256 amount);
    event FundCancelled(uint256 indexed fundId);
    event DepositWithdrawn(uint256 indexed fundId, address indexed member, uint256 amount);

    error ZeroAddress(address account);
    error InvalidToken(address token);
    error ZeroAmount(uint256 amount);
    error InvalidMembers(uint256 memberCount, address duplicateMember);
    error InvalidDepositRounds(uint256 depositRounds, uint256 memberCount);
    error InvalidRoundDuration(uint256 roundDuration, uint256 minimumDuration);
    error InvalidFund(uint256 fundId);
    error FundNotForming(uint256 fundId, FundState state);
    error FundNotActive(uint256 fundId, FundState state);
    error FundNotOver(uint256 fundId, FundState state);
    error NotMember(uint256 fundId, address caller);
    error AlreadyJoined(uint256 fundId, address caller);
    error JoinWindowClosed(uint256 fundId, uint256 joinDeadline);
    error CancellationNotAllowed(uint256 fundId, address caller);
    error AlreadyPaid(uint256 fundId, uint256 round, address caller);
    error RoundNotComplete(uint256 fundId, uint256 round);
    error AlreadyDisbursed(uint256 fundId, uint256 round);
    error RoundDeadlineNotPassed(uint256 fundId, uint256 round, uint256 roundDeadline);
    error NothingToWithdraw(uint256 fundId, address caller);
    error UnexpectedTransferAmount(uint256 expected, uint256 received);

    /// @notice Fixes the ERC-20 USDC contract for all funds.
    /// @param _usdcToken Address of the standard 6-decimal USDC ERC-20 contract.
    constructor(address _usdcToken) {
        if (_usdcToken == address(0)) revert ZeroAddress(_usdcToken);
        if (_usdcToken.code.length == 0) revert InvalidToken(_usdcToken);
        usdcToken = _usdcToken;
    }

    /// @notice Creates a forming fund with an immutable roster and payout order.
    /// @param name Display name of the fund.
    /// @param contribution USDC base units owed by each member in every round.
    /// @param members Ordered roster of 2 to 20 distinct nonzero addresses.
    /// @param roundDuration Seconds allowed per round; at least one hour.
    /// @param depositRounds Installments locked at join, between one and the roster size.
    /// @return fundId The newly created fund's ID.
    function createFund(
        string calldata name,
        uint256 contribution,
        address[] calldata members,
        uint256 roundDuration,
        uint256 depositRounds
    ) external nonReentrant returns (uint256 fundId) {
        uint256 memberCount = members.length;
        if (memberCount < 2 || memberCount > MAX_MEMBERS) revert InvalidMembers(memberCount, address(0));
        if (contribution == 0) revert ZeroAmount(contribution);
        if (depositRounds == 0 || depositRounds > memberCount) revert InvalidDepositRounds(depositRounds, memberCount);
        if (roundDuration < MIN_ROUND_DURATION) revert InvalidRoundDuration(roundDuration, MIN_ROUND_DURATION);

        fundId = ++totalFunds;
        Fund storage fund = _funds[fundId];
        fund.creator = msg.sender;
        fund.name = name;
        fund.installment = contribution;
        fund.depositRounds = depositRounds;
        fund.totalRounds = memberCount;
        fund.roundDuration = roundDuration;
        fund.joinDeadline = block.timestamp + JOIN_WINDOW;
        fund.state = FundState.Forming;

        for (uint256 i = 0; i < memberCount; i++) {
            address member = members[i];
            if (member == address(0)) revert ZeroAddress(member);
            for (uint256 j = 0; j < i; j++) {
                if (members[j] == member) revert InvalidMembers(memberCount, member);
            }
            fund.members.push(member);
        }

        emit FundCreated(fundId, msg.sender, name, contribution, memberCount);
    }

    /// @notice Locks the caller's deposit; the last join automatically starts round one.
    /// @dev Joining is allowed through joinDeadline, inclusive. Requires exact USDC receipt.
    /// @param fundId ID of the forming fund whose roster includes the caller.
    function joinFund(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Forming) revert FundNotForming(fundId, fund.state);
        if (block.timestamp > fund.joinDeadline) revert JoinWindowClosed(fundId, fund.joinDeadline);
        if (!_isMember(fund, msg.sender)) revert NotMember(fundId, msg.sender);
        if (joined[fundId][msg.sender]) revert AlreadyJoined(fundId, msg.sender);

        uint256 amount = fund.depositRounds * fund.installment;
        joined[fundId][msg.sender] = true;
        deposit[fundId][msg.sender] = amount;
        fund.joinedCount += 1;
        bool startsFund = fund.joinedCount == fund.totalRounds;
        if (startsFund) {
            fund.state = FundState.Active;
            fund.currentRound = 1;
            fund.roundDeadline = block.timestamp + fund.roundDuration;
        }

        _pullExact(msg.sender, amount);
        emit Joined(fundId, msg.sender, amount);
        if (startsFund) emit FundStarted(fundId, fund.roundDeadline);
    }

    /// @notice Pays the caller's installment for the current active round.
    /// @dev Late contributions remain allowed until settlement. A complete round is
    ///      released separately by disburse, or by settleRound after its deadline.
    /// @param fundId ID of the active fund.
    function contribute(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (!joined[fundId][msg.sender]) revert NotMember(fundId, msg.sender);

        uint256 round = fund.currentRound;
        if (_paid[fundId][round][msg.sender]) revert AlreadyPaid(fundId, round, msg.sender);
        uint256 amount = fund.installment;
        _paid[fundId][round][msg.sender] = true;
        roundReceived[fundId][round] += amount;

        _pullExact(msg.sender, amount);
        emit Contributed(fundId, round, msg.sender, amount);
    }

    /// @notice Covers all unpaid installments from deposits and releases the late round.
    /// @dev Callable by anyone strictly after the deadline. Exhausted deposits cover
    ///      zero, and the recipient receives the actual, possibly short, pot.
    /// @param fundId ID of the active fund.
    function settleRound(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (block.timestamp <= fund.roundDeadline) revert RoundDeadlineNotPassed(fundId, fund.currentRound, fund.roundDeadline);

        uint256 round = fund.currentRound;
        uint256 memberCount = fund.members.length;
        for (uint256 i = 0; i < memberCount; i++) {
            address member = fund.members[i];
            if (!_paid[fundId][round][member]) {
                uint256 remaining = deposit[fundId][member];
                uint256 cover = remaining < fund.installment ? remaining : fund.installment;
                deposit[fundId][member] = remaining - cover;
                roundReceived[fundId][round] += cover;
                _paid[fundId][round][member] = true;
                emit DepositCovered(fundId, round, member, cover);
            }
        }
        _disburse(fundId, fund);
    }

    /// @notice Credits a complete round's pot to its fixed recipient and advances the fund.
    /// @dev Callable by anyone, without waiting for the deadline. Does not transfer tokens.
    /// @param fundId ID of the active fund.
    function disburse(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Active) revert FundNotActive(fundId, fund.state);
        if (!_isRoundComplete(fundId, fund)) revert RoundNotComplete(fundId, fund.currentRound);
        _disburse(fundId, fund);
    }

    /// @notice Transfers all of the caller's pending pot proceeds to the caller.
    /// @dev No-op when zero; a failed transfer reverts without losing the claim.
    function claim() external nonReentrant {
        uint256 amount = pendingClaims[msg.sender];
        if (amount == 0) return;
        pendingClaims[msg.sender] = 0;
        IERC20(usdcToken).safeTransfer(msg.sender, amount);
        emit Claimed(msg.sender, amount);
    }

    /// @notice Cancels a forming fund so joined members can withdraw their own deposits.
    /// @dev The creator may cancel anytime before start; anyone may cancel strictly
    ///      after joinDeadline. Active and completed funds cannot be cancelled.
    /// @param fundId ID of the forming fund.
    function cancelFund(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Forming) revert FundNotForming(fundId, fund.state);
        if (msg.sender != fund.creator && block.timestamp <= fund.joinDeadline) {
            revert CancellationNotAllowed(fundId, msg.sender);
        }
        fund.state = FundState.Cancelled;
        emit FundCancelled(fundId);
    }

    /// @notice Returns the caller's remaining deposit after completion or cancellation.
    /// @dev A failed transfer reverts without losing the caller's refundable balance.
    /// @param fundId ID of the completed or cancelled fund.
    function withdrawDeposit(uint256 fundId) external nonReentrant {
        Fund storage fund = _getExistingFund(fundId);
        if (fund.state != FundState.Completed && fund.state != FundState.Cancelled) revert FundNotOver(fundId, fund.state);
        if (!joined[fundId][msg.sender]) revert NotMember(fundId, msg.sender);
        uint256 amount = deposit[fundId][msg.sender];
        if (amount == 0) revert NothingToWithdraw(fundId, msg.sender);
        deposit[fundId][msg.sender] = 0;
        IERC20(usdcToken).safeTransfer(msg.sender, amount);
        emit DepositWithdrawn(fundId, msg.sender, amount);
    }

    /// @notice Returns a fund's rules, lifecycle state and ordered member list.
    /// @dev As in V1, an unknown ID returns a zero-initialized struct, not an existing fund.
    /// @param fundId ID to query.
    /// @return The fund data; currentRound is zero before start and stays at N on completion.
    function getFund(uint256 fundId) external view returns (Fund memory) {
        return _funds[fundId];
    }

    /// @notice Reports whether a member paid or was settled from their deposit in a round.
    /// @dev True can include zero coverage after deposit exhaustion; it does not imply a full pot.
    /// @param fundId ID to query.
    /// @param round One-based round number.
    /// @param member Member address to query.
    /// @return Whether that installment has been paid or settled.
    function hasPaid(uint256 fundId, uint256 round, address member) external view returns (bool) {
        return _paid[fundId][round][member];
    }

    /// @notice Returns a member's remaining deposit, also exposed by the deposit getter.
    /// @param fundId ID to query.
    /// @param member Member address to query.
    /// @return Remaining deposit in USDC base units.
    function depositOf(uint256 fundId, address member) external view returns (uint256) {
        return deposit[fundId][member];
    }

    /// @notice Returns the fixed deposit required for joining an existing fund.
    /// @param fundId ID to query.
    /// @return Required deposit in USDC base units.
    function requiredDeposit(uint256 fundId) external view returns (uint256) {
        Fund storage fund = _getExistingFund(fundId);
        return fund.depositRounds * fund.installment;
    }

    /// @notice Reports whether every installment in the current active round is settled.
    /// @param fundId ID to query.
    /// @return False for unknown or non-active funds, otherwise whether all members paid.
    function isRoundComplete(uint256 fundId) external view returns (bool) {
        if (fundId == 0 || fundId > totalFunds) return false;
        Fund storage fund = _funds[fundId];
        if (fund.state != FundState.Active) return false;
        return _isRoundComplete(fundId, fund);
    }

    function _getExistingFund(uint256 fundId) internal view returns (Fund storage fund) {
        if (fundId == 0 || fundId > totalFunds) revert InvalidFund(fundId);
        return _funds[fundId];
    }

    function _isMember(Fund storage fund, address account) internal view returns (bool) {
        uint256 memberCount = fund.members.length;
        for (uint256 i = 0; i < memberCount; i++) {
            if (fund.members[i] == account) return true;
        }
        return false;
    }

    function _isRoundComplete(uint256 fundId, Fund storage fund) internal view returns (bool) {
        uint256 memberCount = fund.members.length;
        uint256 round = fund.currentRound;
        for (uint256 i = 0; i < memberCount; i++) {
            if (!_paid[fundId][round][fund.members[i]]) return false;
        }
        return true;
    }

    function _disburse(uint256 fundId, Fund storage fund) internal {
        uint256 round = fund.currentRound;
        if (_disbursed[fundId][round]) revert AlreadyDisbursed(fundId, round);
        address recipient = fund.members[round - 1];
        uint256 amount = roundReceived[fundId][round];

        _disbursed[fundId][round] = true;
        roundReceived[fundId][round] = 0;
        pendingClaims[recipient] += amount;
        bool completed = round == fund.totalRounds;
        if (completed) {
            fund.state = FundState.Completed;
            fund.roundDeadline = 0;
        } else {
            fund.currentRound = round + 1;
            fund.roundDeadline = block.timestamp + fund.roundDuration;
        }

        emit Disbursed(fundId, round, recipient, amount);
        if (completed) emit FundCompleted(fundId);
    }

    // Callers record effects before this interaction and hold the reentrancy guard.
    // Any non-exact receipt reverts the entire transaction, including those effects.
    function _pullExact(address from, uint256 amount) internal {
        IERC20 token = IERC20(usdcToken);
        uint256 balanceBefore = token.balanceOf(address(this));
        token.safeTransferFrom(from, address(this), amount);
        uint256 balanceAfter = token.balanceOf(address(this));
        if (balanceAfter < balanceBefore) revert UnexpectedTransferAmount(amount, 0);
        uint256 received = balanceAfter - balanceBefore;
        if (received != amount) revert UnexpectedTransferAmount(amount, received);
    }
}

