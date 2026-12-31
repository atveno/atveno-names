// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/resolvers/Multicallable.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: a failing call reverts with its own reason; a
// custom error for a wrong node; multicallWithNodeCheck also checks when the
// node is zero, where ENS skips the check.
pragma solidity 0.8.24;

import {IMulticallable} from "./IMulticallable.sol";
import {ERC165} from "@openzeppelin/contracts/utils/introspection/ERC165.sol";

/// @title Multicallable
/// @notice Batches calls by delegating to this contract itself, so that each one
/// runs with the original caller and passes the same authorisation as alone.
abstract contract Multicallable is IMulticallable, ERC165 {
    /// @notice Thrown when a call is for `actual` instead of `expected`.
    error NodeMismatch(bytes32 expected, bytes32 actual);

    /// @inheritdoc IMulticallable
    function multicall(bytes[] calldata data) external returns (bytes[] memory results) {
        return _multicall(data);
    }

    /// @inheritdoc IMulticallable
    /// @dev For contracts that pass on calls chosen by a user, such as the
    /// registrar controller: with the check, the calls cannot reach another node
    /// that the contract may change.
    function multicallWithNodeCheck(bytes32 node, bytes[] calldata data) external returns (bytes[] memory results) {
        for (uint256 i; i < data.length; ++i) {
            // Skips the selector; reverts if the call has no first argument.
            bytes32 actual = bytes32(data[i][4:36]);
            // One wrong call makes the batch invalid.
            // forge-lint: disable-next-line(require-revert-in-loop)
            if (actual != node) revert NodeMismatch(node, actual);
        }
        return _multicall(data);
    }

    /// @inheritdoc ERC165
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IMulticallable).interfaceId || super.supportsInterface(interfaceId);
    }

    function _multicall(bytes[] calldata data) private returns (bytes[] memory results) {
        results = new bytes[](data.length);
        for (uint256 i; i < data.length; ++i) {
            // Delegates to this contract only, and a failure undoes the batch.
            // forge-lint: disable-next-line(calls-loop)
            (bool success, bytes memory result) = address(this).delegatecall(data[i]);
            if (!success) {
                assembly ("memory-safe") {
                    // forge-lint: disable-next-line(require-revert-in-loop)
                    revert(add(result, 32), mload(result))
                }
            }
            results[i] = result;
        }
    }
}
