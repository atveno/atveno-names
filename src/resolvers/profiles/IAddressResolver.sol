// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/IAddressResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: documentation reworded.
pragma solidity 0.8.24;

/// @title IAddressResolver
/// @notice The addresses of a name by coin type (EIP-2304, ENSIP-9).
interface IAddressResolver {
    /// @notice The address of `node` for `coinType` changed.
    event AddressChanged(bytes32 indexed node, uint256 coinType, bytes newAddress);

    /// @notice The address of `node` for `coinType` in its binary form, or empty.
    function addr(bytes32 node, uint256 coinType) external view returns (bytes memory);
}
