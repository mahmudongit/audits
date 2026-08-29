# 6 — Medium — "Burned" Snow Permanently Locked in Airdrop

**Title:**
SnowmanAirdrop Burns Snow by Sending to Itself With No Recovery Path Locking Funds

**Root + Impact:**
Claimed Snow is transferred to the airdrop contract but never actually burned or made recoverable; the only fee-collection function sweeps WETH and native ETH, leaving the Snow ERC20 permanently stuck.

**Description:**
`claimSnowman` moves the user's Snow to `address(this)` (the airdrop) as a "burn", but there is no `_burn` and no owner-withdraw for Snow. `Snow.collectFee()` only transfers WETH and native ETH, so the accumulated Snow can never be retrieved.

```solidity
// src/SnowmanAirdrop.sol
function claimSnowman(...) external nonReentrant {
    // ...
    @> i_snow.safeTransferFrom(receiver, address(this), amount); // BUG: sent to contract, never burned/recoverable
    // ...
    i_snowman.mintSnowman(receiver, amount);
}

// src/Snow.sol
function collectFee() external onlyCollector {
    uint256 collection = i_weth.balanceOf(address(this));
    i_weth.transfer(s_collector, collection);
    (bool collected,) = payable(s_collector).call{value: address(this).balance}("");
    require(collected, "Fee collection failed!!!");
    @> // BUG: Snow (ERC20) held by the airdrop is never recovered
}
```

**Risk:** Permanent fund lockup.
**Likelihood:** On every successful claim — the Snow ends up stranded in the airdrop.
**Impact:** All claimed Snow is permanently unrecoverable loss if Snow holds value.

**Proof of Concept (Solidity — copy-paste ready):**
```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {Snow} from "../src/Snow.sol";
import {Snowman} from "../src/Snowman.sol";
import {SnowmanAirdrop} from "../src/SnowmanAirdrop.sol";
import {MockWETH} from "../src/mock/MockWETH.sol";

contract PoC is Test {
    using stdJson for string;
    Snow snow; Snowman snowman; SnowmanAirdrop airdrop; MockWETH weth;
    address alice; uint256 aliceKey; address satoshi; address collector;
    bytes32 root; bytes32[] proofAlice;

    function setUp() public {
        weth = new MockWETH();
        collector = makeAddr("collector");
        snow = new Snow(address(weth), 5, collector);
        snowman = new Snowman("data:image/svg+xml;base64,xxx");
        string memory output = vm.readFile(string.concat(vm.projectRoot(), "/script/flakes/output.json"));
        root = output.readBytes32("[0].root");
        proofAlice = output.readBytes32Array("[0].proof");
        airdrop = new SnowmanAirdrop(root, address(snow), address(snowman));
        (alice, aliceKey) = makeAddrAndKey("alice");
        satoshi = makeAddr("satoshi");
    }
    function _mintOneSnow(address who) internal { vm.deal(who, 1000 ether); vm.prank(who); snow.buySnow{value: snow.s_buyFee()}(1); }
    function _approveAirdrop(address who) internal { vm.prank(who); snow.approve(address(airdrop), type(uint256).max); }
    function _sign(address who, uint256 key) internal returns (uint8 v, bytes32 r, bytes32 s) { (v, r, s) = vm.sign(key, airdrop.getMessageHash(who)); }

    function test_medium_lockedSnow() public {
        _mintOneSnow(alice);
        _approveAirdrop(alice);
        (uint8 v, bytes32 r, bytes32 s) = _sign(alice, aliceKey);
        vm.prank(satoshi);
        airdrop.claimSnowman(alice, proofAlice, v, r, s);

        uint256 stuck = snow.balanceOf(address(airdrop));
        assertGt(stuck, 0);
        // Collector fee sweep does NOT recover the locked Snow
        vm.prank(collector);
        snow.collectFee();
        assertEq(snow.balanceOf(address(airdrop)), stuck);
    }
}
```

**Recommended Mitigation (Solidity):**
```solidity
// src/SnowmanAirdrop.sol
function claimSnowman(...) external nonReentrant {
    // ...
    i_snow.safeTransferFrom(receiver, address(this), amount);
    @> i_snow.burn(amount); // actually burn the tokens
    // ...
}

// OR, if a rescue is preferred instead of burning:
// (in Snow.sol, owner-only)
function rescueToken(IERC20 token, address to, uint256 amt) external onlyOwner {
    token.safeTransfer(to, amt);
}
```
