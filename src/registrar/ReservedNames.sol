// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Label} from "../utils/Label.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title ReservedNames
/// @notice The labels that the public cannot register: every label of at most
/// `reservedMaxLength` characters, and those on a list. The owner sets both.
///
/// This contract only answers the question; the registration controller has to
/// ask it. Reserving a label does not touch a registration that exists.
contract ReservedNames is Ownable2Step {
    /// @notice Labels of at most this many characters are reserved. Zero reserves
    /// none by length.
    uint256 public reservedMaxLength;

    /// @notice Whether a label, given as its hash, is on the list. A short label
    /// can be reserved without being on it: see {isReserved}.
    mapping(bytes32 labelHash => bool) public listed;

    /// @notice Labels of at most `maxLength` characters are now reserved.
    event ReservedMaxLengthChanged(uint256 maxLength);

    /// @notice `label` was put on the list or taken off it.
    event ReservedLabelChanged(bytes32 indexed labelHash, string label, bool reserved);

    /// @notice Thrown when `label` cannot be registered in any case, so that a
    /// mistake such as `Alice` for `alice` does not pass unnoticed.
    error InvalidLabel(string label);

    constructor(uint256 maxLength, address initialOwner) Ownable(initialOwner) {
        _setReservedMaxLength(maxLength);
    }

    /// @notice Reserves every label of at most `maxLength` characters.
    function setReservedMaxLength(uint256 maxLength) external onlyOwner {
        _setReservedMaxLength(maxLength);
    }

    /// @notice Puts `labels` on the list, or takes them off it. A label taken off
    /// stays reserved while it is no longer than `reservedMaxLength`.
    function setReserved(string[] calldata labels, bool reserved) external onlyOwner {
        for (uint256 i; i < labels.length; ++i) {
            string calldata label = labels[i];
            // One bad label rejects the whole call: the owner should look again.
            // forge-lint: disable-next-line(require-revert-in-loop)
            if (!Label.isValid(label)) revert InvalidLabel(label);
            bytes32 labelHash = keccak256(bytes(label));
            listed[labelHash] = reserved;
            emit ReservedLabelChanged(labelHash, label, reserved);
        }
    }

    /// @notice Whether `label` is closed to the public, because of its length or
    /// because it is on the list.
    function isReserved(string calldata label) external view returns (bool) {
        return Label.length(label) <= reservedMaxLength || listed[keccak256(bytes(label))];
    }

    function _setReservedMaxLength(uint256 maxLength) private {
        reservedMaxLength = maxLength;
        emit ReservedMaxLengthChanged(maxLength);
    }
}
