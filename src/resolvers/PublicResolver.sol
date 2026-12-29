// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/resolvers/PublicResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: only the address, text and name profiles; no
// NameWrapper; no reverse record for the resolver itself (ReverseClaimer); the
// immutables are public; a custom error for approving oneself.
pragma solidity 0.8.24;

import {INameRegistry} from "../registry/INameRegistry.sol";
import {Multicallable} from "./Multicallable.sol";
import {ResolverBase} from "./ResolverBase.sol";
import {AddrResolver} from "./profiles/AddrResolver.sol";
import {NameResolver} from "./profiles/NameResolver.sol";
import {TextResolver} from "./profiles/TextResolver.sol";

/// @title PublicResolver
/// @notice A resolver any name can use. The records of a node can be changed by
///
/// - its owner in the registry;
/// - operators the owner approved here, for all its nodes;
/// - delegates the owner approved here, for that node;
/// - the two contracts trusted at deployment, for every node.
///
/// As in ENS, approvals in the registry do not count here. Approvals belong to
/// the owner who gave them, so a new owner starts with none of the old ones; the
/// records themselves stay until someone clears or changes them.
contract PublicResolver is Multicallable, AddrResolver, NameResolver, TextResolver {
    /// @notice The registry that says who owns a node.
    INameRegistry public immutable ens;

    /// @notice The registrar controller, which sets the first records of a name
    /// it registers; zero if there is none.
    address public immutable trustedController;

    /// @notice The reverse registrar, which sets primary names; zero if there is
    /// none.
    address public immutable trustedReverseRegistrar;

    mapping(address nodeOwner => mapping(address operator => bool)) private _operators;
    mapping(address nodeOwner => mapping(bytes32 node => mapping(address delegate => bool))) private _delegates;

    /// @notice `owner` approved `operator` for all its nodes, or revoked it.
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    /// @notice `owner` approved `delegate` for `node`, or revoked it.
    event Approved(address owner, bytes32 indexed node, address indexed delegate, bool indexed approved);

    /// @notice Thrown when an account would approve itself.
    error SelfApproval();

    /// @param registry The registry.
    /// @param controller A contract that may change the records of every node. It
    /// must only ever do so for the node being registered.
    /// @param reverseRegistrar A contract that may change the records of every
    /// node. It must only ever do so for reverse nodes.
    // Zero is allowed for both contracts and trusts nobody.
    // forge-lint: disable-next-line(missing-zero-check)
    constructor(INameRegistry registry, address controller, address reverseRegistrar) {
        ens = registry;
        trustedController = controller;
        trustedReverseRegistrar = reverseRegistrar;
    }

    /// @notice Lets `operator` change the records of every node of the caller, or
    /// revokes it.
    function setApprovalForAll(address operator, bool approved) external {
        if (operator == msg.sender) revert SelfApproval();
        _operators[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    /// @notice Lets `delegate` change the records of `node` while the caller owns
    /// it, or revokes it.
    function approve(bytes32 node, address delegate, bool approved) external {
        if (delegate == msg.sender) revert SelfApproval();
        _delegates[msg.sender][node][delegate] = approved;
        emit Approved(msg.sender, node, delegate, approved);
    }

    /// @notice Whether `operator` may change the records of every node of
    /// `nodeOwner`.
    function isApprovedForAll(address nodeOwner, address operator) public view returns (bool) {
        return _operators[nodeOwner][operator];
    }

    /// @notice Whether `delegate` may change the records of `node` while
    /// `nodeOwner` owns it.
    function isApprovedFor(address nodeOwner, bytes32 node, address delegate) public view returns (bool) {
        return _delegates[nodeOwner][node][delegate];
    }

    /// @inheritdoc ResolverBase
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(Multicallable, AddrResolver, NameResolver, TextResolver)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    /// @inheritdoc ResolverBase
    function isAuthorised(bytes32 node) internal view override returns (bool) {
        if (msg.sender == trustedController || msg.sender == trustedReverseRegistrar) return true;
        address nodeOwner = ens.owner(node);
        return nodeOwner == msg.sender || isApprovedForAll(nodeOwner, msg.sender)
            || isApprovedFor(nodeOwner, node, msg.sender);
    }
}
