// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/registry/ENS.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: renamed from ENS; parameters renamed
// where they shadowed a function; documentation added.
pragma solidity 0.8.24;

/// @title INameRegistry
/// @notice The registry interface. Selectors and events are those of ENS, so
/// that software written for ENS works unchanged.
interface INameRegistry {
    /// @notice The owner of `node` assigned `owner` to its subnode `label`.
    event NewOwner(bytes32 indexed node, bytes32 indexed label, address owner);

    /// @notice `node` was transferred to `owner`.
    event Transfer(bytes32 indexed node, address owner);

    /// @notice The resolver of `node` changed.
    event NewResolver(bytes32 indexed node, address resolver);

    /// @notice The TTL of `node` changed.
    event NewTTL(bytes32 indexed node, uint64 ttl);

    /// @notice `owner` approved `operator` for all its nodes, or revoked it.
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    /// @notice Sets the owner, resolver and TTL of `node`.
    function setRecord(bytes32 node, address newOwner, address newResolver, uint64 newTTL) external;

    /// @notice Sets the owner, resolver and TTL of the subnode `label` of `node`.
    function setSubnodeRecord(bytes32 node, bytes32 label, address newOwner, address newResolver, uint64 newTTL)
        external;

    /// @notice Sets the owner of the subnode `label` of `node`, creating it if
    /// needed, and returns the subnode.
    function setSubnodeOwner(bytes32 node, bytes32 label, address newOwner) external returns (bytes32);

    /// @notice Sets the resolver of `node`.
    function setResolver(bytes32 node, address newResolver) external;

    /// @notice Transfers `node` to `newOwner`.
    function setOwner(bytes32 node, address newOwner) external;

    /// @notice Sets the TTL of `node`, in seconds.
    function setTTL(bytes32 node, uint64 newTTL) external;

    /// @notice Lets `operator` manage every node of the caller, or revokes it.
    function setApprovalForAll(address operator, bool approved) external;

    /// @notice The owner of `node`, or zero if it has none.
    function owner(bytes32 node) external view returns (address);

    /// @notice The resolver of `node`, or zero if it has none.
    function resolver(bytes32 node) external view returns (address);

    /// @notice The TTL of `node`, in seconds.
    function ttl(bytes32 node) external view returns (uint64);

    /// @notice Whether `node` has an owner in storage.
    function recordExists(bytes32 node) external view returns (bool);

    /// @notice Whether `operator` may manage every node of `nodeOwner`.
    function isApprovedForAll(address nodeOwner, address operator) external view returns (bool);
}
