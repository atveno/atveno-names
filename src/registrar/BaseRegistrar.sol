// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/ethregistrar/BaseRegistrarImplementation.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: OpenZeppelin 5 with ERC721Enumerable
// and Ownable2Step; the owner, token name and symbol are constructor
// parameters; `register` takes the plain label and stores it; `registerOnly`
// is dropped; expired tokens cannot be transferred or approved, enforced in
// `_update` and `_approve`; a zero duration and expiries that would overflow
// with the grace period revert; custom errors.
pragma solidity 0.8.24;

import {INameRegistry} from "../registry/INameRegistry.sol";
import {IBaseRegistrar} from "./IBaseRegistrar.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ERC721Enumerable} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @title BaseRegistrar
/// @notice Owns one top-level node in the registry and issues its second-level
/// names as ERC-721 tokens. Controllers appointed by the owner register and
/// renew names; the registrar stores each plain label so that names can be
/// listed from the enumeration alone.
///
/// A name has an owner until it expires. It then stays in its holder's wallet,
/// but cannot be transferred, approved or reclaimed, and `ownerOf` reverts;
/// after the grace period anyone can register it again, which moves the token.
/// `balanceOf` and the enumeration still count expired tokens: check
/// `nameExpires`.
contract BaseRegistrar is ERC721Enumerable, Ownable2Step, IBaseRegistrar {
    /// @notice How long an expired name stays reserved for its holder to renew.
    uint256 public constant GRACE_PERIOD = 90 days;

    /// @notice The registry. The getter keeps its ENS name.
    INameRegistry public immutable ens;

    /// @notice The node of the top-level name, such as `namehash("atv")`.
    bytes32 public immutable baseNode;

    /// @notice Whether an address is a controller.
    mapping(address controller => bool) public controllers;

    mapping(uint256 id => uint256) private _expiries;
    mapping(uint256 id => string) private _labels;

    /// @notice Thrown when the registrar does not own `baseNode` in the registry.
    error RegistrarNotLive();

    /// @notice Thrown when `caller` is not a controller.
    error NotController(address caller);

    /// @notice Thrown when token `id` is registered or in its grace period.
    error NameNotAvailable(uint256 id);

    /// @notice Thrown when token `id` has expired, or its grace period is over
    /// for a renewal.
    error NameExpired(uint256 id);

    /// @notice Thrown when a duration is zero, or the expiry plus the grace
    /// period would not fit in 256 bits.
    error InvalidDuration(uint256 duration);

    /// @notice Thrown when `caller` is neither the holder of token `id` nor
    /// approved for it.
    error NotAuthorised(uint256 id, address caller);

    modifier live() {
        if (ens.owner(baseNode) != address(this)) revert RegistrarNotLive();
        _;
    }

    modifier onlyController() {
        if (!controllers[msg.sender]) revert NotController(msg.sender);
        _;
    }

    constructor(
        INameRegistry registry,
        bytes32 topLevelNode,
        address initialOwner,
        string memory tokenName,
        string memory tokenSymbol
    ) ERC721(tokenName, tokenSymbol) Ownable(initialOwner) {
        ens = registry;
        baseNode = topLevelNode;
    }

    // Owner

    /// @inheritdoc IBaseRegistrar
    function addController(address controller) external onlyOwner {
        controllers[controller] = true;
        emit ControllerAdded(controller);
    }

    /// @inheritdoc IBaseRegistrar
    function removeController(address controller) external onlyOwner {
        controllers[controller] = false;
        emit ControllerRemoved(controller);
    }

    /// @inheritdoc IBaseRegistrar
    function setResolver(address resolver) external onlyOwner {
        ens.setResolver(baseNode, resolver);
    }

    // Controllers

    /// @inheritdoc IBaseRegistrar
    /// @dev Label checks (size, characters, reserved names) are the
    /// controller's job; this contract hashes whatever it is given.
    function register(string calldata label, address registrant, uint256 duration)
        external
        live
        onlyController
        returns (uint256 expires)
    {
        uint256 id = uint256(keccak256(bytes(label)));
        if (!available(id)) revert NameNotAvailable(id);
        expires = _extend(block.timestamp, duration);

        _expiries[id] = expires;
        if (bytes(_labels[id]).length == 0) _labels[id] = label;
        // A name registered again takes the token from its last holder.
        if (_ownerOf(id) != address(0)) _burn(id);
        // Not `_safeMint`, as in ENS: a receiver hook would run in the middle of
        // a registration. The controller decides who may receive a name.
        // forge-lint: disable-next-line(unsafe-oz-erc721-mint)
        _mint(registrant, id);
        emit NameRegistered(id, registrant, expires);

        // The returned node is not needed.
        // forge-lint: disable-next-line(unused-return)
        ens.setSubnodeOwner(baseNode, bytes32(id), registrant);
    }

    /// @inheritdoc IBaseRegistrar
    function renew(uint256 id, uint256 duration) external live onlyController returns (uint256 expires) {
        uint256 current = _expiries[id];
        // A name that was never registered has expiry zero and fails here too.
        if (_isFree(current)) revert NameExpired(id);
        expires = _extend(current, duration);

        _expiries[id] = expires;
        emit NameRenewed(id, expires);
    }

    // Holders

    /// @inheritdoc IBaseRegistrar
    function reclaim(uint256 id, address newOwner) external live {
        address holder = ownerOf(id);
        if (!_isAuthorized(holder, msg.sender, id)) revert NotAuthorised(id, msg.sender);
        // forge-lint: disable-next-line(unused-return)
        ens.setSubnodeOwner(baseNode, bytes32(id), newOwner);
    }

    // Views

    /// @inheritdoc IBaseRegistrar
    function nameExpires(uint256 id) external view returns (uint256) {
        return _expiries[id];
    }

    /// @inheritdoc IBaseRegistrar
    function available(uint256 id) public view returns (bool) {
        return _isFree(_expiries[id]);
    }

    /// @inheritdoc IBaseRegistrar
    function labelOf(uint256 id) external view returns (string memory) {
        return _labels[id];
    }

    /// @notice The holder of token `id`. Reverts if the token does not exist or
    /// the name has expired.
    function ownerOf(uint256 id) public view override(ERC721, IERC721) returns (address) {
        address holder = super.ownerOf(id);
        if (_isExpired(id)) revert NameExpired(id);
        return holder;
    }

    /// @notice ERC-165: ERC-721 with metadata and enumeration, and `reclaim`.
    function supportsInterface(bytes4 interfaceId) public view override(ERC721Enumerable, IERC165) returns (bool) {
        return interfaceId == IBaseRegistrar.reclaim.selector || super.supportsInterface(interfaceId);
    }

    // Internals

    // Expiries are days to years away, so the few seconds of leeway a miner has
    // over block timestamps do not matter here.

    function _isExpired(uint256 id) private view returns (bool) {
        // forge-lint: disable-next-line(block-timestamp)
        return _expiries[id] <= block.timestamp;
    }

    /// @dev Whether a name with expiry `expires` is past its grace period.
    function _isFree(uint256 expires) private view returns (bool) {
        // forge-lint: disable-next-line(block-timestamp)
        return expires + GRACE_PERIOD < block.timestamp;
    }

    /// @dev `from + duration`, rejecting a zero duration and any expiry for which
    /// `available` would overflow later and lock the name for good.
    function _extend(uint256 from, uint256 duration) private pure returns (uint256) {
        if (duration == 0 || duration > type(uint256).max - GRACE_PERIOD - from) revert InvalidDuration(duration);
        return from + duration;
    }

    /// @dev `auth` is zero only for this contract's own mint and burn, which
    /// must work on expired tokens; every transfer has a non-zero `auth`.
    /// `ownerOf` reverts for an expired name.
    function _update(address to, uint256 id, address auth) internal override returns (address) {
        if (auth != address(0)) ownerOf(id);
        return super._update(to, id, auth);
    }

    /// @dev OpenZeppelin 5 approves without calling `ownerOf`, which is where ENS
    /// gets its expiry check, so call it here.
    function _approve(address to, uint256 id, address auth, bool emitEvent) internal override {
        if (auth != address(0)) ownerOf(id);
        super._approve(to, id, auth, emitEvent);
    }
}
