// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Namehash} from "./Namehash.sol";

/// @title Label
/// @notice Measures and checks one label, such as `alice` in `alice.atv`.
library Label {
    /// @notice The number of characters (Unicode code points) in `label`. For
    /// valid UTF-8 it is what `StringUtils.strlen` of ENS returns.
    /// @dev Malformed UTF-8 is counted without its stray continuation bytes, so
    /// they cannot make a label look longer, and thus cheaper, than it is.
    function length(string memory label) internal pure returns (uint256 count) {
        bytes memory data = bytes(label);
        for (uint256 i; i < data.length; ++i) {
            // 10xxxxxx continues a character; any other byte starts one.
            if ((data[i] & 0xC0) != 0x80) ++count;
        }
    }

    /// @notice Whether `label` could be a normalised label: it is not empty, not
    /// longer than {Namehash-MAX_LABEL_SIZE} bytes, and has no dot and no ASCII
    /// upper-case letter.
    /// @dev This only rejects what can never be normalised. `true` does not mean
    /// that the label is: ENSIP-15 is too large to run on-chain, so clients
    /// normalise names before they use them.
    function isValid(string memory label) internal pure returns (bool) {
        bytes memory data = bytes(label);
        if (data.length == 0 || data.length > Namehash.MAX_LABEL_SIZE) return false;
        for (uint256 i; i < data.length; ++i) {
            bytes1 char = data[i];
            if (char == "." || (char >= "A" && char <= "Z")) return false;
        }
        return true;
    }
}
