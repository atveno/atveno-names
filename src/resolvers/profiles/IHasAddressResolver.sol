// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/IHasAddressResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation reworded.
pragma solidity 0.8.24;

/// @title IHasAddressResolver
/// @notice Tells a stored address from the default one.
interface IHasAddressResolver {
    /// @notice Whether `node` has an address stored for exactly `coinType`.
    function hasAddr(bytes32 node, uint256 coinType) external view returns (bool);
}
