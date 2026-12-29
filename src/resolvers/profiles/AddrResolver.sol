// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/resolvers/profiles/AddrResolver.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: storage is private; the two setters share one
// authorisation check; documentation reworded.
pragma solidity 0.8.24;

import {COIN_TYPE_DEFAULT, COIN_TYPE_ETH, CoinType} from "../../utils/CoinType.sol";
import {ResolverBase} from "../ResolverBase.sol";
import {IAddrResolver} from "./IAddrResolver.sol";
import {IAddressResolver} from "./IAddressResolver.sol";
import {IHasAddressResolver} from "./IHasAddressResolver.sol";

/// @title AddrResolver
/// @notice Address records. `addr(node)` is the record for coin type 60, the one
/// wallets read when they send on the chain they are connected to; on Atveno it
/// is therefore the Atveno address.
///
/// An EVM coin type without a record of its own falls back to the record for
/// {COIN_TYPE_DEFAULT} (ENSIP-19).
abstract contract AddrResolver is IAddrResolver, IAddressResolver, IHasAddressResolver, ResolverBase {
    mapping(uint64 version => mapping(bytes32 node => mapping(uint256 coinType => bytes))) private _addresses;

    /// @notice Thrown when an address for an EVM coin type is neither empty nor
    /// 20 bytes long.
    error InvalidEVMAddress(bytes addressBytes);

    /// @notice Sets the address of `node` for coin type 60. Zero is stored as an
    /// address; to remove the record, set empty bytes.
    function setAddr(bytes32 node, address newAddress) external authorised(node) {
        _setAddr(node, COIN_TYPE_ETH, abi.encodePacked(newAddress));
    }

    /// @notice Sets the address of `node` for `coinType`, in its binary form.
    /// Empty bytes remove it.
    function setAddr(bytes32 node, uint256 coinType, bytes calldata addressBytes) external authorised(node) {
        if (addressBytes.length != 0 && addressBytes.length != 20 && CoinType.isEVM(coinType)) {
            revert InvalidEVMAddress(addressBytes);
        }
        _setAddr(node, coinType, addressBytes);
    }

    /// @inheritdoc IAddrResolver
    function addr(bytes32 node) external view returns (address payable) {
        // Records for EVM coin types are empty or 20 bytes long.
        // forge-lint: disable-next-line(unsafe-typecast)
        return payable(address(bytes20(addr(node, COIN_TYPE_ETH))));
    }

    /// @inheritdoc IAddressResolver
    function addr(bytes32 node, uint256 coinType) public view returns (bytes memory addressBytes) {
        mapping(uint256 => bytes) storage addresses = _addresses[recordVersions[node]][node];
        addressBytes = addresses[coinType];
        if (addressBytes.length == 0 && CoinType.isEVM(coinType)) {
            addressBytes = addresses[COIN_TYPE_DEFAULT];
        }
    }

    /// @inheritdoc IHasAddressResolver
    function hasAddr(bytes32 node, uint256 coinType) external view returns (bool) {
        return _addresses[recordVersions[node]][node][coinType].length != 0;
    }

    /// @inheritdoc ResolverBase
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IAddrResolver).interfaceId || interfaceId == type(IAddressResolver).interfaceId
            || interfaceId == type(IHasAddressResolver).interfaceId || super.supportsInterface(interfaceId);
    }

    function _setAddr(bytes32 node, uint256 coinType, bytes memory addressBytes) private {
        _addresses[recordVersions[node]][node][coinType] = addressBytes;
        emit AddressChanged(node, coinType, addressBytes);
        // An address for this coin type is empty or 20 bytes long.
        // forge-lint: disable-next-line(unsafe-typecast)
        if (coinType == COIN_TYPE_ETH) emit AddrChanged(node, address(bytes20(addressBytes)));
    }
}
