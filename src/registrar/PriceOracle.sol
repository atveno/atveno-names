// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0,
// contracts/ethregistrar/StablePriceOracle.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: prices are in wei of the native coin per
// year instead of USD per second, and the owner can change them; no USD oracle;
// amounts are rounded up; the premium is always zero and `premium` is dropped.
pragma solidity 0.8.24;

import {Label} from "../utils/Label.sol";
import {IPriceOracle} from "./IPriceOracle.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @title PriceOracle
/// @notice Prices a name by the number of characters in its label. The owner
/// sets an annual price for labels of 1, 2, 3, 4 and 5 or more characters.
///
/// A new price applies to the next registration or renewal, including one that
/// is already waiting to be mined. This contract checks no label: whether a
/// name can be registered is up to the controller.
contract PriceOracle is IPriceOracle, Ownable2Step, IERC165 {
    uint256 private constant YEAR = 365 days;

    // The price for labels of n characters is at n - 1, the last one is for all
    // longer labels too.
    uint256[5] private _annualPrices;

    /// @notice The annual prices in wei, for labels of 1, 2, 3, 4 and 5 or more
    /// characters, are now `prices`.
    event AnnualPricesChanged(uint256[5] prices);

    constructor(uint256[5] memory prices, address initialOwner) Ownable(initialOwner) {
        _setAnnualPrices(prices);
    }

    /// @notice Sets the annual prices in wei, for labels of 1, 2, 3, 4 and 5 or
    /// more characters. Zero makes names of that length free.
    function setAnnualPrices(uint256[5] calldata prices) external onlyOwner {
        _setAnnualPrices(prices);
    }

    /// @inheritdoc IPriceOracle
    /// @dev `annualPrice * duration / 365 days`, rounded up, so that splitting a
    /// duration never makes it cheaper. Neither the current expiry nor the time
    /// since a name expired changes the price.
    function price(string calldata name, uint256, uint256 duration) external view returns (Price memory) {
        uint256 annual = annualPrice(Label.length(name));
        return Price({base: Math.ceilDiv(annual * duration, YEAR), premium: 0});
    }

    /// @notice The price in wei of one year for a label of `length` characters.
    function annualPrice(uint256 length) public view returns (uint256) {
        // An empty label is no name; ENS prices it like one character, too.
        if (length == 0) length = 1;
        return _annualPrices[Math.min(length, _annualPrices.length) - 1];
    }

    /// @inheritdoc IERC165
    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == type(IERC165).interfaceId || interfaceId == type(IPriceOracle).interfaceId;
    }

    function _setAnnualPrices(uint256[5] memory prices) private {
        _annualPrices = prices;
        emit AnnualPricesChanged(prices);
    }
}
