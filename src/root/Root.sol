// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/root/Root.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: the owner is a constructor parameter and
// changes in two steps (Ownable2Step, through Controllable); the registry is
// immutable; a custom error for locked names.
pragma solidity 0.8.24;

import {INameRegistry} from "../registry/INameRegistry.sol";
import {Controllable} from "./Controllable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @title Root
/// @notice Owns the root node of the registry. Controllers appointed by the
/// owner assign top-level names; the owner can lock a top-level name for good.
///
/// The registry's root node must be transferred to this contract after
/// deployment. Nothing here can transfer it away again.
contract Root is Controllable, IERC165 {
    bytes32 private constant ROOT_NODE = bytes32(0);

    /// @notice The registry. The getter keeps its ENS name.
    INameRegistry public immutable ens;

    /// @notice Whether a top-level name, given as a label hash, is locked.
    mapping(bytes32 label => bool) public locked;

    /// @notice The top-level name `label` was locked.
    event TLDLocked(bytes32 indexed label);

    /// @notice Thrown when a locked top-level name would be assigned.
    error TopLevelNameLocked(bytes32 label);

    constructor(INameRegistry registry, address initialOwner) Ownable(initialOwner) {
        ens = registry;
    }

    /// @notice Assigns the top-level name with hash `label` to `newOwner`.
    /// Controllers can reassign a name that is in use until it is locked.
    function setSubnodeOwner(bytes32 label, address newOwner) external onlyController {
        if (locked[label]) revert TopLevelNameLocked(label);
        // The returned node is not needed.
        // forge-lint: disable-next-line(unused-return)
        ens.setSubnodeOwner(ROOT_NODE, label, newOwner);
    }

    /// @notice Sets the resolver of the root node.
    function setResolver(address resolver) external onlyOwner {
        ens.setResolver(ROOT_NODE, resolver);
    }

    /// @notice Locks the top-level name with hash `label`, for good: it can never
    /// be assigned here again, even if it has no owner yet. Its owner in the
    /// registry keeps it and can still transfer it there.
    function lock(bytes32 label) external onlyOwner {
        locked[label] = true;
        emit TLDLocked(label);
    }

    /// @inheritdoc IERC165
    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == type(IERC165).interfaceId;
    }
}
