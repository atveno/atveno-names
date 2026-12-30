// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/ethregistrar/IPriceOracle.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: documentation only.
pragma solidity 0.8.24;

/// @title IPriceOracle
/// @notice Tells a registration controller what a name costs.
interface IPriceOracle {
    /// @dev Both amounts are in wei; a buyer pays their sum.
    struct Price {
        uint256 base;
        uint256 premium;
    }

    /// @notice The price to register or renew `name`.
    /// @param name The label, without the top-level name.
    /// @param expires When the name currently expires; zero for a new
    /// registration.
    /// @param duration For how many seconds it is registered or renewed.
    function price(string calldata name, uint256 expires, uint256 duration) external view returns (Price memory);
}
