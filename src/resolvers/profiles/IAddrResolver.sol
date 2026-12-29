// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/IAddrResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation reworded.
pragma solidity 0.8.24;

/// @title IAddrResolver
/// @notice The address of a name on this chain (EIP-137).
interface IAddrResolver {
    /// @notice The address of `node` changed.
    event AddrChanged(bytes32 indexed node, address a);

    /// @notice The address of `node`, or zero if it has none.
    function addr(bytes32 node) external view returns (address payable);
}
