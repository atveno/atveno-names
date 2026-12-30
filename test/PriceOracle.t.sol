// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPriceOracle} from "../src/registrar/IPriceOracle.sol";
import {PriceOracle} from "../src/registrar/PriceOracle.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Test, stdError} from "forge-std/Test.sol";

contract PriceOracleTest is Test {
    uint256 internal constant YEAR = 365 days;

    address internal owner = makeAddr("owner");
    address internal stranger = makeAddr("stranger");

    PriceOracle internal oracle;

    function setUp() public {
        oracle = new PriceOracle(_defaults(), owner);
    }

    /// The defaults for the test network in docs/design.md.
    function _defaults() internal pure returns (uint256[5] memory) {
        return [uint256(1000 ether), 500 ether, 100 ether, 10 ether, 1 ether];
    }

    function _base(string memory label, uint256 duration) internal view returns (uint256) {
        IPriceOracle.Price memory price = oracle.price(label, 0, duration);
        assertEq(price.premium, 0);
        return price.base;
    }

    // Construction and owner

    function test_Construction() public {
        uint256[5] memory prices = [uint256(5), 4, 3, 2, 1];
        vm.expectEmit();
        emit PriceOracle.AnnualPricesChanged(prices);
        PriceOracle other = new PriceOracle(prices, stranger);

        assertEq(other.owner(), stranger);
        for (uint256 length = 1; length <= 5; ++length) {
            assertEq(other.annualPrice(length), 6 - length);
        }
    }

    function test_RevertWhen_InitialOwnerIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new PriceOracle(_defaults(), address(0));
    }

    function testFuzz_OwnerChangesThePrices(uint256[5] calldata prices) public {
        vm.expectEmit(address(oracle));
        emit PriceOracle.AnnualPricesChanged(prices);
        vm.prank(owner);
        oracle.setAnnualPrices(prices);

        for (uint256 i; i < 5; ++i) {
            assertEq(oracle.annualPrice(i + 1), prices[i]);
        }
    }

    function testFuzz_RevertWhen_CallerIsNotTheOwner(address caller) public {
        vm.assume(caller != owner);
        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller));
        oracle.setAnnualPrices([uint256(0), 0, 0, 0, 0]);
        assertEq(oracle.annualPrice(5), 1 ether);
    }

    function test_OwnershipMovesInTwoSteps() public {
        vm.prank(owner);
        oracle.transferOwnership(stranger);
        assertEq(oracle.owner(), owner);
        vm.prank(stranger);
        oracle.acceptOwnership();
        assertEq(oracle.owner(), stranger);
    }

    // Prices

    function test_PriceOfOneYearByLength() public view {
        assertEq(_base("a", YEAR), 1000 ether);
        assertEq(_base("ab", YEAR), 500 ether);
        assertEq(_base("abc", YEAR), 100 ether);
        assertEq(_base("abcd", YEAR), 10 ether);
        assertEq(_base("abcde", YEAR), 1 ether);
        assertEq(_base("a-much-longer-label", YEAR), 1 ether);
    }

    function test_LengthIsInCharacters() public view {
        assertEq(_base(unicode"é", YEAR), 1000 ether); // 2 bytes
        assertEq(_base(unicode"€€€", YEAR), 100 ether); // 9 bytes
        assertEq(_base(unicode"café", YEAR), 10 ether); // 5 bytes
    }

    function testFuzz_FiveOrMoreCharactersCostTheSame(uint256 length) public view {
        length = bound(length, 5, type(uint256).max);
        assertEq(oracle.annualPrice(length), 1 ether);
    }

    function test_AnEmptyLabelIsPricedLikeOneCharacter() public view {
        assertEq(oracle.annualPrice(0), 1000 ether);
        assertEq(_base("", YEAR), 1000 ether);
    }

    function test_PriceFollowsTheDuration() public view {
        assertEq(_base("alice", 0), 0);
        assertEq(_base("alice", YEAR / 2), 0.5 ether);
        assertEq(_base("alice", 3 * YEAR), 3 ether);
        // Not whole numbers of wei: 31709791983.76 and 767123287671232876.71.
        assertEq(_base("alice", 1), 31_709_791_984);
        assertEq(_base("abcd", 28 days), 767_123_287_671_232_877);
    }

    function test_FreeNames() public {
        vm.prank(owner);
        oracle.setAnnualPrices([uint256(1000 ether), 500 ether, 100 ether, 10 ether, 0]);
        assertEq(_base("alice", YEAR), 0);
        assertEq(_base("abcd", YEAR), 10 ether);
    }

    function testFuzz_ExpiryDoesNotMatter(uint256 expires, uint256 duration) public view {
        duration = bound(duration, 0, 100 * YEAR);
        IPriceOracle.Price memory price = oracle.price("alice", expires, duration);
        assertEq(price.base, _base("alice", duration));
        assertEq(price.premium, 0);
    }

    /// The smallest whole amount that covers `annual * duration / YEAR`.
    function testFuzz_RoundsUp(uint256 annual, uint256 duration) public {
        annual = bound(annual, 1, type(uint128).max);
        duration = bound(duration, 1, 1000 * YEAR);
        _setAll(annual);

        uint256 base = _base("alice", duration);
        assertGe(base * YEAR, annual * duration);
        assertLt((base - 1) * YEAR, annual * duration);
    }

    function testFuzz_SplittingADurationIsNeverCheaper(uint256 annual, uint256 first, uint256 second) public {
        annual = bound(annual, 0, type(uint128).max);
        first = bound(first, 0, 1000 * YEAR);
        second = bound(second, 0, 1000 * YEAR);
        _setAll(annual);

        assertGe(_base("alice", first) + _base("alice", second), _base("alice", first + second));
    }

    /// Too large a duration must fail, not wrap around to a low price.
    function testFuzz_RevertWhen_ThePriceOverflows(uint256 annual, uint256 duration) public {
        annual = bound(annual, 2, type(uint256).max);
        duration = bound(duration, type(uint256).max / annual + 1, type(uint256).max);
        _setAll(annual);

        vm.expectRevert(stdError.arithmeticError);
        oracle.price("alice", 0, duration);
    }

    function _setAll(uint256 annual) internal {
        vm.prank(owner);
        oracle.setAnnualPrices([annual, annual, annual, annual, annual]);
    }

    // Compatibility with ENS. Literals from `cast sig`.

    function test_PriceHasTheSelectorOfENS() public view {
        assertEq(IPriceOracle.price.selector, bytes4(0x50e9a715));
        assertTrue(oracle.supportsInterface(0x50e9a715));
        assertTrue(oracle.supportsInterface(0x01ffc9a7)); // ERC-165
        assertFalse(oracle.supportsInterface(0xffffffff));
    }
}
