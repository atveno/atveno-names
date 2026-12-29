// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/ethregistrar/IBaseRegistrar.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: `register` takes the plain label instead
// of its token id; `registerOnly` and `NameMigrated` are dropped (no name
// wrapper, no migration); `labelOf` is new; documentation added.
pragma solidity 0.8.24;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// @title IBaseRegistrar
/// @notice The registrar of one top-level name. Each second-level name is an
/// ERC-721 token whose id is `uint256(keccak256(label))`.
interface IBaseRegistrar is IERC721 {
    /// @notice The owner appointed `controller`.
    event ControllerAdded(address indexed controller);

    /// @notice The owner dismissed `controller`.
    event ControllerRemoved(address indexed controller);

    /// @notice Token `id` was registered to `owner` until `expires`.
    event NameRegistered(uint256 indexed id, address indexed owner, uint256 expires);

    /// @notice Token `id` was renewed until `expires`.
    event NameRenewed(uint256 indexed id, uint256 expires);

    /// @notice Lets `controller` register and renew names.
    function addController(address controller) external;

    /// @notice Stops `controller` from registering and renewing names.
    function removeController(address controller) external;

    /// @notice Sets the resolver of the top-level name in the registry.
    function setResolver(address resolver) external;

    /// @notice The expiry of token `id`, as a Unix time; zero if it was never
    /// registered.
    function nameExpires(uint256 id) external view returns (uint256);

    /// @notice Whether token `id` can be registered: it was never registered, or
    /// its grace period is over.
    function available(uint256 id) external view returns (bool);

    /// @notice Registers `label` to `registrant` for `duration` seconds and
    /// returns the expiry. Only a controller can do this.
    function register(string calldata label, address registrant, uint256 duration) external returns (uint256);

    /// @notice Extends token `id` by `duration` seconds and returns the new
    /// expiry. Only a controller can do this.
    function renew(uint256 id, uint256 duration) external returns (uint256);

    /// @notice Sets the owner of the name in the registry to `newOwner`. The
    /// token's holder, or an address it approved, can do this.
    function reclaim(uint256 id, address newOwner) external;

    /// @notice The plain label of token `id`, such as `alice` for `alice.atv`;
    /// empty if it was never registered.
    function labelOf(uint256 id) external view returns (string memory);
}
