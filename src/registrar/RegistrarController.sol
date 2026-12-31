// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/ethregistrar/ETHRegistrarController.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes:
// - no referrer, no reverse records, no name wrapper, no ERC-20 recovery;
// - labels are checked and reserved names refused;
// - `makeCommitment` also rejects labels and owners that cannot work;
// - a commitment can be made again from the second it expires;
// - the first records are set while this contract still owns the node, so the
//   resolver does not have to trust it;
// - a renewal that would leave the name expired is refused;
// - a name registered again always starts with a new resolver, TTL and records;
// - refunds forward all gas, so that contract wallets can receive them.
pragma solidity 0.8.24;

import {INameRegistry} from "../registry/INameRegistry.sol";
import {IMulticallable} from "../resolvers/IMulticallable.sol";
import {ResolverBase} from "../resolvers/ResolverBase.sol";
import {IVersionableResolver} from "../resolvers/profiles/IVersionableResolver.sol";
import {Label} from "../utils/Label.sol";
import {Namehash} from "../utils/Namehash.sol";
import {BaseRegistrar} from "./BaseRegistrar.sol";
import {IPriceOracle} from "./IPriceOracle.sol";
import {IRegistrarController} from "./IRegistrarController.sol";
import {ReservedNames} from "./ReservedNames.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ERC165} from "@openzeppelin/contracts/utils/introspection/ERC165.sol";
import {ERC165Checker} from "@openzeppelin/contracts/utils/introspection/ERC165Checker.sol";

/// @title RegistrarController
/// @notice Sells the names of a {BaseRegistrar} to the public.
///
/// A registration is committed to first and revealed at least
/// `minCommitmentAge` seconds later. Someone who copies a reveal from the
/// mempool needs a commitment of their own, and would have to keep the original
/// out of the chain until that one is old enough.
contract RegistrarController is IRegistrarController, ERC165 {
    /// @notice The shortest registration, in seconds.
    uint256 public constant MIN_REGISTRATION_DURATION = 28 days;

    /// @notice The registry. The getter keeps its ENS name.
    INameRegistry public immutable ens;

    /// @notice The registrar whose names this contract sells.
    BaseRegistrar public immutable registrar;

    /// @notice The node of the top-level name.
    bytes32 public immutable baseNode;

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

    /// @notice Thrown when `commitment` was never made, or has been used.
    error CommitmentNotFound(bytes32 commitment);

    /// @notice Thrown when `commitment` can only be revealed from `minimumTime`.
    error CommitmentTooNew(bytes32 commitment, uint256 minimumTime, uint256 currentTime);

    /// @notice Thrown when `commitment` expired at `maximumTime`.
    error CommitmentTooOld(bytes32 commitment, uint256 maximumTime, uint256 currentTime);

    /// @notice Thrown when `label` is registered or in its grace period.
    error NameNotAvailable(string label);

    /// @notice Thrown when `label` is not for sale: see {ReservedNames}.
    error NameReserved(string label);

    /// @notice Thrown when a renewal would end at `expires`, which has passed.
    error RenewalTooShort(string label, uint256 expires);

    /// @notice Thrown when less was sent than the name costs.
    error InsufficientValue(uint256 cost, uint256 sent);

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
        baseNode = baseRegistrar.baseNode();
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

    /// @inheritdoc IRegistrarController
    function register(Registration calldata registration) external payable {
        string calldata label = registration.label;
        uint256 id = _tokenId(label);
        bytes32 commitment = makeCommitment(registration);
        if (reservedNames.isReserved(label)) revert NameReserved(label);
        if (!registrar.available(id)) revert NameNotAvailable(label);
        _useCommitment(commitment);

        (IPriceOracle.Price memory price, uint256 cost) = _charge(label, registration.duration);

        // This contract holds the name until it is set up.
        bool isRegisteredAgain = registrar.nameExpires(id) != 0;
        uint256 expires = registrar.register(label, address(this), registration.duration);
        // Every contract called up to here was chosen at deployment.
        // forge-lint: disable-next-line(reentrancy-events)
        emit NameRegistered(label, bytes32(id), registration.owner, price.base, price.premium, expires);

        // From here on, code chosen by the caller runs: the resolver, and the
        // caller itself when it gets a refund. It can call this contract again,
        // but the commitment is used up and the name is taken.
        _setUp(registration, id, isRegisteredAgain);
        _refund(cost);
    }

    /// @inheritdoc IRegistrarController
    /// @dev Reserved names can be renewed: reserving one must not take it from its
    /// holder.
    function renew(string calldata label, uint256 duration) external payable {
        uint256 id = _tokenId(label);
        (, uint256 cost) = _charge(label, duration);
        uint256 expires = registrar.renew(id, duration);
        // In the grace period, a short renewal can end before now. The caller
        // would pay and the name would still be expired.
        // forge-lint: disable-next-line(block-timestamp)
        if (expires <= block.timestamp) revert RenewalTooShort(label, expires);
        // Every contract called up to here was chosen at deployment.
        // forge-lint: disable-next-line(reentrancy-events)
        emit NameRenewed(label, bytes32(id), cost, expires);
        _refund(cost);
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

    /// @notice ERC-165: {IRegistrarController}.
    function supportsInterface(bytes4 interfaceId) public view override returns (bool) {
        return interfaceId == type(IRegistrarController).interfaceId || super.supportsInterface(interfaceId);
    }

    // Internals

    /// @dev Reverts unless `commitment` is old enough and has not expired; then
    /// deletes it, so that it cannot be used twice.
    // The minimum age allows for the leeway that miners have over block
    // timestamps: see docs/design.md.
    // forge-lint: disable-next-item(block-timestamp)
    function _useCommitment(bytes32 commitment) private {
        uint256 madeAt = commitments[commitment];
        if (madeAt == 0) revert CommitmentNotFound(commitment);
        if (madeAt + minCommitmentAge > block.timestamp) {
            revert CommitmentTooNew(commitment, madeAt + minCommitmentAge, block.timestamp);
        }
        if (madeAt + maxCommitmentAge <= block.timestamp) {
            revert CommitmentTooOld(commitment, madeAt + maxCommitmentAge, block.timestamp);
        }
        delete commitments[commitment];
    }

    /// @dev Sets the first records of a name this contract holds, and hands the
    /// name over to its owner.
    function _setUp(Registration calldata registration, uint256 id, bool isRegisteredAgain) private {
        bytes32 node = Namehash.namehash(baseNode, bytes32(id));
        address resolver = registration.resolver;
        if (resolver != address(0)) {
            // Records outlive a registration. Without this, the name would still
            // point to the address of its last holder.
            if (isRegisteredAgain && ERC165Checker.supportsInterface(resolver, type(IVersionableResolver).interfaceId))
            {
                ResolverBase(resolver).clearRecords(node);
            }
            // The node check keeps the caller from changing other names through
            // this contract, in case the resolver trusts it with all of them.
            if (registration.data.length != 0) {
                // The results are not needed; a call that fails reverts.
                // forge-lint: disable-next-line(unused-return)
                IMulticallable(resolver).multicallWithNodeCheck(node, registration.data);
            }
        }
        // Also without a resolver, to remove the one of the last holder.
        ens.setRecord(node, registration.owner, resolver, 0);
        // Not `safeTransferFrom`, as in ENS: a contract need not know ERC-721 to
        // own a name.
        registrar.transferFrom(address(this), registration.owner, id);
    }

    /// @dev The price now, and its sum; reverts if the caller sent less.
    function _charge(string calldata label, uint256 duration)
        private
        view
        returns (IPriceOracle.Price memory price, uint256 cost)
    {
        price = rentPrice(label, duration);
        cost = price.base + price.premium;
        if (msg.value < cost) revert InsufficientValue(cost, msg.value);
    }

    /// @dev Returns to the caller what it sent above `cost`.
    function _refund(uint256 cost) private {
        if (msg.value > cost) Address.sendValue(payable(msg.sender), msg.value - cost);
    }

    function _tokenId(string calldata label) private pure returns (uint256) {
        return uint256(keccak256(bytes(label)));
    }
}
