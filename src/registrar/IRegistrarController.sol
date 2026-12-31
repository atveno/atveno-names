// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/ethregistrar/IETHRegistrarController.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: no referrer and no reverse records;
// `makeCommitment` and `available` are views; documentation added.
pragma solidity 0.8.24;

import {IPriceOracle} from "./IPriceOracle.sol";

/// @title IRegistrarController
/// @notice Sells names. Registering one takes two transactions: `commit` to a
/// hash of the registration, wait, then reveal the registration itself.
interface IRegistrarController {
    /// @notice `label` was registered to `owner` until `expires`, for
    /// `baseCost + premium` wei.
    event NameRegistered(
        string label,
        bytes32 indexed labelhash,
        address indexed owner,
        uint256 baseCost,
        uint256 premium,
        uint256 expires
    );

    /// @notice `label` was renewed until `expires`, for `cost` wei.
    event NameRenewed(string label, bytes32 indexed labelhash, uint256 cost, uint256 expires);

    /// @notice Everything there is to know about a registration. The commitment
    /// covers all of it.
    /// @param label The label, without the top-level name: `alice` for
    /// `alice.atv`.
    /// @param owner Who gets the name.
    /// @param duration For how many seconds.
    /// @param secret 32 random bytes. With a secret that can be guessed, the
    /// commitment gives the label away.
    /// @param resolver The resolver of the name; zero for none.
    /// @param data Calls to the resolver that set the first records of the name.
    /// The first argument of each must be the node of the name.
    struct Registration {
        string label;
        address owner;
        uint256 duration;
        bytes32 secret;
        address resolver;
        bytes[] data;
    }

    /// @notice What it costs now, in wei, to register or renew `label` for
    /// `duration` seconds.
    function rentPrice(string calldata label, uint256 duration) external view returns (IPriceOracle.Price memory);

    /// @notice Whether anyone can register `label` now.
    function available(string calldata label) external view returns (bool);

    /// @notice The commitment for `registration`. Reverts if it could never be
    /// registered as it is.
    /// @dev Whoever answers this call learns the label and the secret. Unless you
    /// trust that node, hash the ABI-encoded registration yourself.
    function makeCommitment(Registration calldata registration) external view returns (bytes32 commitment);

    /// @notice Records `commitment` at the time of this block.
    function commit(bytes32 commitment) external;

    /// @notice Registers a name that was committed to. Anyone can send this call
    /// and pay for it; the name goes to the owner in `registration`.
    ///
    /// The price is the one at the time of the call. The value sent is the most
    /// the caller will pay: the call reverts if the name costs more, and returns
    /// what is left if it costs less.
    function register(Registration calldata registration) external payable;

    /// @notice Extends a name by `duration` seconds, counted from its current
    /// expiry. Anyone can pay for any name that is registered or in its grace
    /// period; the holder stays the same. The price and the value sent work as in
    /// {register}.
    function renew(string calldata label, uint256 duration) external payable;
}
