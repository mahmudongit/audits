# 1 — Critical — `Snowman.mintSnowman` Missing Access Control

**Title:**
Snowman.mintSnowman Missing Access Control Allows Unlimited Free NFT Minting

**Root + Impact:**
The only function that creates Snowman NFTs has no caller restriction, so any account can mint an unbounded supply, completely defeating the gated Merkle/EIP-712 airdrop and destroying the collection's value.

**Description:**
`Snowman.mintSnowman` is `external` with no `onlyOwner`, `onlyAirdrop`, or role modifier. It mints `amount` NFTs to an arbitrary receiver. The airdrop is the only intended caller, yet nothing enforces that, allowing anyone to mint an unlimited number of NFTs for free.

```solidity
// src/Snowman.sol
function mintSnowman(address receiver, uint256 amount) external {
    @> // BUG: no onlyOwner / onlyAirdrop / role check of any kind
    for (uint256 i = 0; i < amount; i++) {
        _safeMint(receiver, s_TokenCounter);
        emit SnowmanMinted(receiver, s_TokenCounter);
        s_TokenCounter++;
    }
}
```

**Risk:** Broken access control / unauthorized minting.
**Likelihood:** Continuously — any externally owned account or contract calls the function at will.
**Impact:** Unlimited free NFTs minted by anyone; the airdrop's scarcity and value are destroyed.

**Proof of Concept (Solidity — copy-paste ready):**
```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Snowman} from "../src/Snowman.sol";

contract PoC is Test {
    Snowman snowman;
    address attacker;

    function setUp() public {
        snowman = new Snowman("data:image/svg+xml;base64,xxx");
        attacker = makeAddr("attacker");
    }

    function test_critical_openMint() public {
        vm.prank(attacker);
        snowman.mintSnowman(attacker, 100);
        assertEq(snowman.balanceOf(attacker), 100);
    }
}
```

**Recommended Mitigation (Solidity):**
```solidity
// src/Snowman.sol
function mintSnowman(address receiver, uint256 amount) external onlyOwner {
    for (uint256 i = 0; i < amount; i++) {
        _safeMint(receiver, s_TokenCounter);
        emit SnowmanMinted(receiver, s_TokenCounter);
        s_TokenCounter++;
    }
}
// Alternatively, restrict exclusively to the airdrop:
// require(msg.sender == address(i_airdrop), "Snowman: not airdrop");
```
