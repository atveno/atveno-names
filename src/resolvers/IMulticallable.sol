// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/resolvers/IMulticallable.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation added.
pragma solidity 0.8.24;

/// @title IMulticallable
/// @notice Several calls to a resolver in one.
interface IMulticallable {
    /// @notice Runs every call in `data` as the caller and returns the results.
    /// Reverts if one of them does.
    function multicall(bytes[] calldata data) external returns (bytes[] memory results);

    /// @notice The same, but every call must have `node` as its first argument.
    function multicallWithNodeCheck(bytes32 node, bytes[] calldata data) external returns (bytes[] memory results);
}
