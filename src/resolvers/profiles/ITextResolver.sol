// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/ITextResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation reworded.
pragma solidity 0.8.24;

/// @title ITextResolver
/// @notice Text records of a name by key (EIP-634, ENSIP-5).
interface ITextResolver {
    /// @notice The text of `node` for `key` changed.
    event TextChanged(bytes32 indexed node, string indexed indexedKey, string key, string value);

    /// @notice The text of `node` for `key`, or empty.
    function text(bytes32 node, string calldata key) external view returns (string memory);
}
