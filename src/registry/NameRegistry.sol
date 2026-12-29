// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/registry/ENSRegistry.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes:
// - renamed from ENSRegistry;
// - the owner of the root node is a constructor parameter, not the deployer,
//   and the constructor logs it;
// - custom errors instead of a revert without a reason;
// - subnodes are hashed by the Namehash library;
// - storage is private, functions are not virtual, parameters are renamed where
//   they shadowed a function.
pragma solidity 0.8.24;

import {Namehash} from "../utils/Namehash.sol";
import {INameRegistry} from "./INameRegistry.sol";

/// @title NameRegistry
/// @notice Records the owner, resolver and TTL of every node. A node is the
/// namehash of a name (see {Namehash}).
///
/// A node is managed by its owner and by the operators its owner approved. The
/// owner of a node also controls its subnodes: it can create them and take them
/// back at any time, whoever owns them. The registry knows nothing about
/// expiry; that is the registrar's business.
contract NameRegistry is INameRegistry {
    struct Record {
        address owner;
        address resolver;
        uint64 ttl;
    }

    /// @notice Thrown when `caller` is neither the owner of `node` nor an
    /// operator the owner approved.
    error Unauthorised(bytes32 node, address caller);

    /// @notice Thrown when the root node would have no owner, which could never
    /// be repaired.
    error ZeroRootOwner();

    mapping(bytes32 node => Record) private _records;
    mapping(address nodeOwner => mapping(address operator => bool)) private _operators;

    /// Permits modifications only by the owner of `node` or its operators.
    modifier authorised(bytes32 node) {
        address nodeOwner = _records[node].owner;
        if (nodeOwner != msg.sender && !_operators[nodeOwner][msg.sender]) revert Unauthorised(node, msg.sender);
        _;
    }

    /// @param rootOwner The first owner of the root node. It is a parameter so
    /// that the registry can be deployed through a factory.
    constructor(address rootOwner) {
        if (rootOwner == address(0)) revert ZeroRootOwner();
        _records[bytes32(0)].owner = rootOwner;
        emit Transfer(bytes32(0), rootOwner);
    }

    /// @inheritdoc INameRegistry
    function setRecord(bytes32 node, address newOwner, address newResolver, uint64 newTTL) external {
        setOwner(node, newOwner);
        _setResolverAndTTL(node, newResolver, newTTL);
    }

    /// @inheritdoc INameRegistry
    function setSubnodeRecord(bytes32 node, bytes32 label, address newOwner, address newResolver, uint64 newTTL)
        external
    {
        bytes32 subnode = setSubnodeOwner(node, label, newOwner);
        _setResolverAndTTL(subnode, newResolver, newTTL);
    }

    /// @inheritdoc INameRegistry
    function setOwner(bytes32 node, address newOwner) public authorised(node) {
        _records[node].owner = newOwner;
        emit Transfer(node, newOwner);
    }

    /// @inheritdoc INameRegistry
    function setSubnodeOwner(bytes32 node, bytes32 label, address newOwner) public authorised(node) returns (bytes32) {
        bytes32 subnode = Namehash.namehash(node, label);
        _records[subnode].owner = newOwner;
        emit NewOwner(node, label, newOwner);
        return subnode;
    }

    /// @inheritdoc INameRegistry
    function setResolver(bytes32 node, address newResolver) external authorised(node) {
        _records[node].resolver = newResolver;
        emit NewResolver(node, newResolver);
    }

    /// @inheritdoc INameRegistry
    function setTTL(bytes32 node, uint64 newTTL) external authorised(node) {
        _records[node].ttl = newTTL;
        emit NewTTL(node, newTTL);
    }

    /// @inheritdoc INameRegistry
    function setApprovalForAll(address operator, bool approved) external {
        _operators[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    /// @inheritdoc INameRegistry
    /// @dev As in ENS, a node owned by the registry itself reads as having no
    /// owner: nobody can act as its owner, only the parent can reassign it.
    function owner(bytes32 node) external view returns (address) {
        address nodeOwner = _records[node].owner;
        return nodeOwner == address(this) ? address(0) : nodeOwner;
    }

    /// @inheritdoc INameRegistry
    function resolver(bytes32 node) external view returns (address) {
        return _records[node].resolver;
    }

    /// @inheritdoc INameRegistry
    function ttl(bytes32 node) external view returns (uint64) {
        return _records[node].ttl;
    }

    /// @inheritdoc INameRegistry
    function recordExists(bytes32 node) external view returns (bool) {
        return _records[node].owner != address(0);
    }

    /// @inheritdoc INameRegistry
    function isApprovedForAll(address nodeOwner, address operator) external view returns (bool) {
        return _operators[nodeOwner][operator];
    }

    /// Writes and logs only what changes.
    function _setResolverAndTTL(bytes32 node, address newResolver, uint64 newTTL) private {
        Record storage record = _records[node];
        if (newResolver != record.resolver) {
            record.resolver = newResolver;
            emit NewResolver(node, newResolver);
        }
        if (newTTL != record.ttl) {
            record.ttl = newTTL;
            emit NewTTL(node, newTTL);
        }
    }
}
