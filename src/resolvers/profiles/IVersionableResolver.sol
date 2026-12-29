// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/IVersionableResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation added.
pragma solidity 0.8.24;

/// @title IVersionableResolver
/// @notice Records belong to a version of their node; a new version starts empty.
interface IVersionableResolver {
    /// @notice The records of `node` were cleared.
    event VersionChanged(bytes32 indexed node, uint64 newVersion);

    /// @notice The current record version of `node`.
    function recordVersions(bytes32 node) external view returns (uint64);
}
