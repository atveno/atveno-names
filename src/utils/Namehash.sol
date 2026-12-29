// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/utils/NameCoder.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: only the namehash of a parent node and a
// label hash is taken over; labelhash and the namehash of a dotted name are
// new, with the label sizes NameCoder.encode accepts.
pragma solidity 0.8.24;

/// @title Namehash
/// @notice Hashes names to registry nodes (EIP-137). The root node is zero; the
/// node of `label.parent` is `keccak256(node of parent, keccak256(label))`.
///
/// Nothing here normalises: `Atv` and `atv` are different nodes. Names must be
/// normalised (ENSIP-15) before they get here.
library Namehash {
    /// @notice The longest label, in bytes: a DNS-encoded name stores the size
    /// of a label in one byte.
    uint256 internal constant MAX_LABEL_SIZE = 255;

    /// @notice Thrown when a label of `name` is empty or longer than
    /// {MAX_LABEL_SIZE}; `size` is its size in bytes.
    error InvalidLabelSize(string name, uint256 size);

    /// @notice The hash of a single label.
    function labelhash(string memory label) internal pure returns (bytes32) {
        return keccak256(bytes(label));
    }

    /// @notice The node of the child with `labelHash` under `parentNode`.
    function namehash(bytes32 parentNode, bytes32 labelHash) internal pure returns (bytes32 node) {
        // Uses the scratch space, so it allocates no memory.
        assembly ("memory-safe") {
            mstore(0, parentNode)
            mstore(32, labelHash)
            node := keccak256(0, 64)
        }
    }

    /// @notice The node of a dotted name such as `alice.atv`. The empty string is
    /// the root. Reverts if a label is empty or too long, so `atv.`, `.atv` and
    /// `a..atv` are errors.
    function namehash(string memory name) internal pure returns (bytes32 node) {
        bytes memory data = bytes(name);
        if (data.length == 0) return node;

        // Labels are hashed from the last one to the first: data[i:end] is the
        // current label whenever a dot, or the start of the name, precedes i.
        uint256 end = data.length;
        for (uint256 i = end;; --i) {
            if (i != 0 && data[i - 1] != ".") continue;

            uint256 size = end - i;
            // One bad label makes the whole name invalid.
            // forge-lint: disable-next-line(require-revert-in-loop)
            if (size == 0 || size > MAX_LABEL_SIZE) revert InvalidLabelSize(name, size);
            bytes32 labelHash;
            assembly ("memory-safe") {
                labelHash := keccak256(add(add(data, 32), i), size)
            }
            node = namehash(node, labelHash);

            if (i == 0) return node;
            end = i - 1;
        }
    }
}
