// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/ethregistrar/ETHRegistrarController.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes:
// - no referrer, no reverse records, no name wrapper, no ERC-20 recovery;
// - labels are checked and reserved names refused;
// - `makeCommitment` also rejects labels and owners that cannot work;
// - a commitment can be made again from the second it expires.
pragma solidity 0.8.24;

import {INameRegistry} from "../registry/INameRegistry.sol";
import {Label} from "../utils/Label.sol";
import {BaseRegistrar} from "./BaseRegistrar.sol";
import {IPriceOracle} from "./IPriceOracle.sol";
import {IRegistrarController} from "./IRegistrarController.sol";
import {ReservedNames} from "./ReservedNames.sol";

/// @title RegistrarController
/// @notice Sells the names of a {BaseRegistrar} to the public.
///
/// A registration is committed to first and revealed at least
/// `minCommitmentAge` seconds later. Someone who copies a reveal from the
/// mempool needs a commitment of their own, which is not old enough before the
/// original has been mined.
contract RegistrarController is IRegistrarController {
    /// @notice The shortest registration, in seconds.
    uint256 public constant MIN_REGISTRATION_DURATION = 28 days;

    /// @notice The registry. The getter keeps its ENS name.
    INameRegistry public immutable ens;

    /// @notice The registrar whose names this contract sells.
    BaseRegistrar public immutable registrar;

    /// @notice Says what a name costs.
    IPriceOracle public immutable prices;

    /// @notice Says which names are not for sale.
    ReservedNames public immutable reservedNames;

    /// @notice How old a commitment must be to be revealed, in seconds.
    uint256 public immutable minCommitmentAge;

    /// @notice From which age on a commitment has expired, in seconds.
    uint256 public immutable maxCommitmentAge;

    /// @notice When a commitment was made, as a Unix time; zero if it never was
    /// or has been used.
    mapping(bytes32 commitment => uint256) public commitments;

    /// @notice Thrown when `label` could not be normalised: see {Label-isValid}.
    error InvalidLabel(string label);

    /// @notice Thrown when a name would be lost on `owner`: it is zero, or one of
    /// the contracts that manage names.
    error InvalidOwner(address owner);

    /// @notice Thrown when a registration is for less than
    /// {MIN_REGISTRATION_DURATION}.
    error DurationTooShort(uint256 duration);

    /// @notice Thrown when a registration has records but no resolver.
    error ResolverRequiredWhenDataSupplied();

    /// @notice Thrown when `commitment` was made before and has not expired.
    error UnexpiredCommitmentExists(bytes32 commitment);

    /// @notice Thrown when the maximum commitment age is not above the minimum.
    error MaxCommitmentAgeTooLow();

    /// @notice Thrown when the maximum commitment age reaches back beyond 1970.
    error MaxCommitmentAgeTooHigh();

    constructor(
        BaseRegistrar baseRegistrar,
        IPriceOracle priceOracle,
        ReservedNames reserved,
        uint256 minAge,
        uint256 maxAge
    ) {
        if (maxAge <= minAge) revert MaxCommitmentAgeTooLow();
        // Otherwise a commitment never made, with time zero, would look unexpired.
        // forge-lint: disable-next-line(block-timestamp)
        if (maxAge > block.timestamp) revert MaxCommitmentAgeTooHigh();
        ens = baseRegistrar.ens();
        registrar = baseRegistrar;
        prices = priceOracle;
        reservedNames = reserved;
        minCommitmentAge = minAge;
        maxCommitmentAge = maxAge;
    }

    /// @inheritdoc IRegistrarController
    function commit(bytes32 commitment) external {
        // Making it again would restart the wait, so that anyone who sees a
        // commitment could hold up its reveal.
        // forge-lint: disable-next-line(block-timestamp)
        if (commitments[commitment] + maxCommitmentAge > block.timestamp) revert UnexpiredCommitmentExists(commitment);
        commitments[commitment] = block.timestamp;
    }

    // Views

    /// @notice Whether `label` could be registered at all, as far as its form
    /// goes: see {Label-isValid}.
    function valid(string calldata label) external pure returns (bool) {
        return Label.isValid(label);
    }

    /// @inheritdoc IRegistrarController
    function available(string calldata label) external view returns (bool) {
        return Label.isValid(label) && !reservedNames.isReserved(label) && registrar.available(_tokenId(label));
    }

    /// @inheritdoc IRegistrarController
    function rentPrice(string calldata label, uint256 duration) public view returns (IPriceOracle.Price memory) {
        return prices.price(label, registrar.nameExpires(_tokenId(label)), duration);
    }

    /// @inheritdoc IRegistrarController
    function makeCommitment(Registration calldata registration) public view returns (bytes32 commitment) {
        if (!Label.isValid(registration.label)) revert InvalidLabel(registration.label);
        address owner = registration.owner;
        // The registry reads a node it owns itself as having no owner. The other
        // two would keep the name and never do anything with it.
        if (owner == address(0) || owner == address(ens) || owner == address(registrar) || owner == address(this)) {
            revert InvalidOwner(owner);
        }
        if (registration.duration < MIN_REGISTRATION_DURATION) revert DurationTooShort(registration.duration);
        if (registration.data.length != 0 && registration.resolver == address(0)) {
            revert ResolverRequiredWhenDataSupplied();
        }
        return keccak256(abi.encode(registration));
    }

    // Internals

    function _tokenId(string calldata label) private pure returns (uint256) {
        return uint256(keccak256(bytes(label)));
    }
}
