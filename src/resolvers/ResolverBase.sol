// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/resolvers/ResolverBase.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: a custom error instead of a revert without a
// reason; documentation reworded.
pragma solidity 0.8.24;

import {IVersionableResolver} from "./profiles/IVersionableResolver.sol";
import {ERC165} from "@openzeppelin/contracts/utils/introspection/ERC165.sol";

/// @title ResolverBase
/// @notice What every record profile shares: authorisation and versions.
abstract contract ResolverBase is ERC165, IVersionableResolver {
    /// @inheritdoc IVersionableResolver
    mapping(bytes32 node => uint64) public recordVersions;

    /// @notice Thrown when `caller` may not change the records of `node`.
    error Unauthorised(bytes32 node, address caller);

    modifier authorised(bytes32 node) {
        if (!isAuthorised(node)) revert Unauthorised(node, msg.sender);
        _;
    }

    /// @notice Clears every record of `node` by starting a new version.
    function clearRecords(bytes32 node) external authorised(node) {
        uint64 newVersion = ++recordVersions[node];
        emit VersionChanged(node, newVersion);
    }

    /// @inheritdoc ERC165
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IVersionableResolver).interfaceId || super.supportsInterface(interfaceId);
    }

    /// @dev Whether the caller may change the records of `node`.
    function isAuthorised(bytes32 node) internal view virtual returns (bool);
}
