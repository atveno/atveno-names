// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/utils/ENSIP19.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True Names
// Limited, MIT licence. Changes: only the coin type test is taken over, as one
// function.
pragma solidity 0.8.24;

/// @dev The coin type of Ethereum (SLIP-44), and of `addr(bytes32)` on any chain.
uint256 constant COIN_TYPE_ETH = 60;

/// @dev The default address for every EVM chain (ENSIP-19).
uint256 constant COIN_TYPE_DEFAULT = 1 << 31;

/// @title CoinType
/// @notice Coin types of EVM chains. A chain other than Ethereum has the coin
/// type `0x80000000 | chainId` (ENSIP-11).
library CoinType {
    /// @notice Whether addresses for `coinType` are EVM addresses.
    function isEVM(uint256 coinType) internal pure returns (bool) {
        return coinType == COIN_TYPE_ETH || (coinType >= COIN_TYPE_DEFAULT && coinType < 2 * COIN_TYPE_DEFAULT);
    }
}
