// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/root/Controllable.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: Ownable2Step instead of Ownable;
// abstract; a custom error instead of a revert string.
pragma solidity 0.8.24;

import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title Controllable
/// @notice An owned contract whose owner appoints controllers. The owner is not
/// a controller unless it appoints itself.
abstract contract Controllable is Ownable2Step {
    /// @notice Whether an address is a controller.
    mapping(address controller => bool) public controllers;

    /// @notice `controller` was appointed or dismissed.
    event ControllerChanged(address indexed controller, bool enabled);

    /// @notice Thrown when `caller` is not a controller.
    error NotController(address caller);

    modifier onlyController() {
        if (!controllers[msg.sender]) revert NotController(msg.sender);
        _;
    }

    /// @notice Appoints or dismisses `controller`. Only the owner can do this.
    function setController(address controller, bool enabled) external onlyOwner {
        controllers[controller] = enabled;
        emit ControllerChanged(controller, enabled);
    }
}
