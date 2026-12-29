// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/TextResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: storage is private; documentation reworded.
pragma solidity 0.8.24;

import {ResolverBase} from "../ResolverBase.sol";
import {ITextResolver} from "./ITextResolver.sol";

/// @title TextResolver
/// @notice Text records. Keys and values are arbitrary: whoever displays them
/// must escape them.
abstract contract TextResolver is ITextResolver, ResolverBase {
    mapping(uint64 version => mapping(bytes32 node => mapping(string key => string))) private _texts;

    /// @notice Sets the text of `node` for `key`. An empty value removes it.
    function setText(bytes32 node, string calldata key, string calldata value) external authorised(node) {
        _texts[recordVersions[node]][node][key] = value;
        emit TextChanged(node, key, key, value);
    }

    /// @inheritdoc ITextResolver
    function text(bytes32 node, string calldata key) external view returns (string memory) {
        return _texts[recordVersions[node]][node][key];
    }

    /// @inheritdoc ResolverBase
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(ITextResolver).interfaceId || super.supportsInterface(interfaceId);
    }
}
