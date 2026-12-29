// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/INameResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation reworded.
pragma solidity 0.8.24;

/// @title INameResolver
/// @notice The name of a reverse node (EIP-181, ENSIP-3).
interface INameResolver {
    /// @notice The name of `node` changed.
    event NameChanged(bytes32 indexed node, string name);

    /// @notice The name of `node`, or empty. Anyone can claim any name for their
    /// own reverse node: check that the name resolves back to the address.
    function name(bytes32 node) external view returns (string memory);
}
