// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/NameResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: storage is private; documentation reworded.
pragma solidity 0.8.24;

import {ResolverBase} from "../ResolverBase.sol";
import {INameResolver} from "./INameResolver.sol";

/// @title NameResolver
/// @notice Name records, used by reverse nodes.
abstract contract NameResolver is INameResolver, ResolverBase {
    mapping(uint64 version => mapping(bytes32 node => string)) private _names;

    /// @notice Sets the name of `node`. An empty name removes it.
    function setName(bytes32 node, string calldata newName) external authorised(node) {
        _names[recordVersions[node]][node] = newName;
        emit NameChanged(node, newName);
    }

    /// @inheritdoc INameResolver
    function name(bytes32 node) external view returns (string memory) {
        return _names[recordVersions[node]][node];
    }

    /// @inheritdoc ResolverBase
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(INameResolver).interfaceId || super.supportsInterface(interfaceId);
    }
}
