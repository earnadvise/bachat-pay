// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @dev Minimal surface shared by every test token (MockERC20, HookToken, FeeToken).
interface ITestToken {
    function mint(address to, uint256 amount) external;
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

interface IHookReceiver {
    function onTokensReceived(address from, uint256 amount) external;
}

/// @dev ERC-20 with a per-address blocklist (USDC-style) and an ERC-777-style
///      receive hook that fires AFTER balances are updated.
contract HookToken {
    string public name = "Hook USDC";
    string public symbol = "hUSDC";
    uint8 public decimals = 6;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public blocked;
    mapping(address => bool) public notify;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function setBlocked(address a, bool b) external {
        blocked[a] = b;
    }

    function setNotify(address a, bool b) external {
        notify[a] = b;
    }

    function mint(address to, uint256 amount) external {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "HookToken: allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(!blocked[from] && !blocked[to], "HookToken: blocked");
        require(balanceOf[from] >= amount, "HookToken: balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        if (notify[to]) IHookReceiver(to).onTokensReceived(from, amount);
    }
}

/// @dev ERC-20 that delivers a different amount than requested:
///      received = amount - amount*feeBps/10000 - flatFee + bonus.
contract FeeToken {
    string public name = "Fee USDC";
    string public symbol = "fUSDC";
    uint8 public decimals = 6;
    uint256 public totalSupply;
    uint256 public feeBps;
    uint256 public flatFee;
    uint256 public bonus;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function setFees(uint256 _feeBps, uint256 _flatFee, uint256 _bonus) external {
        feeBps = _feeBps;
        flatFee = _flatFee;
        bonus = _bonus;
    }

    function mint(address to, uint256 amount) external {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "FeeToken: allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(balanceOf[from] >= amount, "FeeToken: balance");
        uint256 fee = (amount * feeBps) / 10_000 + flatFee;
        if (fee > amount) fee = amount;
        uint256 received = amount - fee + bonus;
        balanceOf[from] -= amount;
        balanceOf[to] += received;
        totalSupply = totalSupply - amount + received;
        emit Transfer(from, to, received);
    }
}

/// @dev Contract account used as a vault owner / pot recipient / fee recipient.
///      On token receipt (via HookToken.setNotify) it re-enters `target` once with `data`.
contract ReentrantAttacker is IHookReceiver {
    address public target;
    bytes public data;
    bool public bubble;
    bool public armed;
    bool public lastOk;
    bytes public lastRet;
    uint256 public hits;

    function arm(address t, bytes calldata d, bool b) external {
        target = t;
        data = d;
        bubble = b;
        armed = true;
    }

    function exec(address t, bytes calldata d) external returns (bytes memory r) {
        bool ok;
        (ok, r) = t.call(d);
        if (!ok) {
            assembly {
                revert(add(r, 32), mload(r))
            }
        }
    }

    function onTokensReceived(address, uint256) external override {
        hits++;
        if (!armed) return;
        armed = false;
        (bool ok, bytes memory ret) = target.call(data);
        lastOk = ok;
        lastRet = ret;
        if (!ok && bubble) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}
