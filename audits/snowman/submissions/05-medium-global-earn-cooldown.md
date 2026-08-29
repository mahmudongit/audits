# 5 — Medium — Global `s_earnTimer` Causes Earn DoS / Griefing

**Title:**
Snow.s_earnTimer Is Global Not Per-User Causing Protocol-Wide Earn Cooldown and Griefing

**Root + Impact:**
The earn cooldown is stored in a single global variable, so only one free Snow can be earned per week across the entire protocol, and `buySnow` resets that timer — letting an attacker keep `earnSnow` permanently disabled.

**Description:**
`s_earnTimer` is a single storage slot shared by all users. `earnSnow` reverts if fewer than 1 week have passed since the *last* earn by *anyone*. `buySnow` also writes `s_earnTimer`, so a repeated buyer can keep pushing the cooldown forward and block all free earning.

```solidity
// src/Snow.sol
@> uint256 private s_earnTimer; // BUG: single global variable, not per-user

function earnSnow() external canFarmSnow {
    @> if (s_earnTimer != 0 && block.timestamp < (s_earnTimer + 1 weeks)) {
        revert S__Timer(); // blocks EVERY user for 1 week after any single earn
    }
    _mint(msg.sender, 1);
    @> s_earnTimer = block.timestamp; // shared across all users
}

function buySnow(uint256 amount) external payable canFarmSnow {
    // ...
    @> s_earnTimer = block.timestamp; // BUG: buySnow resets the earn cooldown (griefing)
}
```

**Risk:** Denial of service / griefing of free distribution.
**Likelihood:** Continuously — any user earning blocks all others for a week, and an attacker repeatedly calling `buySnow` keeps `earnSnow` disabled.
**Impact:** Legitimate users cannot earn free Snow; an attacker can keep `earnSnow` disabled for the whole 12-week window.

**Proof of Concept (Solidity — copy-paste ready):**
```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Snow} from "../src/Snow.sol";
import {MockWETH} from "../src/mock/MockWETH.sol";

contract PoC is Test {
    Snow snow; address alice; address bob; address attacker;

    function setUp() public {
        snow = new Snow(address(new MockWETH()), 5, makeAddr("collector"));
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        attacker = makeAddr("attacker");
    }

    function test_medium_globalEarnCooldown() public {
        vm.prank(alice);
        snow.earnSnow(); // ok, sets the single global timer
        vm.expectRevert(Snow.S__Timer.selector);
        vm.prank(bob);
        snow.earnSnow(); // blocked for EVERYONE for 1 week

        // buySnow writes the same global timer -> griefers can keep blocking earn
        vm.prank(attacker);
        snow.buySnow{value: snow.s_buyFee()}(1);
        vm.expectRevert(Snow.S__Timer.selector);
        vm.prank(alice);
        snow.earnSnow(); // still blocked even though alice did not earn recently
    }
}
```

**Recommended Mitigation (Solidity):**
```solidity
// src/Snow.sol
@> mapping(address => uint256) private s_earnTimer; // per-user cooldown

function earnSnow() external canFarmSnow {
    if (s_earnTimer[msg.sender] != 0 && block.timestamp < (s_earnTimer[msg.sender] + 1 weeks)) {
        revert S__Timer();
    }
    _mint(msg.sender, 1);
    s_earnTimer[msg.sender] = block.timestamp;
}

function buySnow(uint256 amount) external payable canFarmSnow {
    // ... do NOT touch s_earnTimer here
}
```
