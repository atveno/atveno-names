// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// Test fixture for tools/london-guard-test.sh, outside src/ so that Foundry
/// never builds it. It uses every Cancun instruction that solc 0.8.24 offers
/// in inline assembly; compiled for Cancun, the London guard must report each
/// of them, and solc must refuse to compile it for London.
contract CancunOnly {
    function run(uint256 slot) external returns (bytes32 hash, uint256 fee, uint256 value) {
        assembly {
            tstore(slot, 1)
            value := tload(slot)
            mcopy(0x80, 0x00, 0x40)
            hash := blobhash(0)
            fee := blobbasefee()
        }
    }
}
