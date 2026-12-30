// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ReservedNames} from "../src/registrar/ReservedNames.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Test} from "forge-std/Test.sol";

contract ReservedNamesTest is Test {
    // Literals from `cast keccak`.
    bytes32 internal constant ALICE_LABEL = 0x9c0257114eb9399a2985f8e75dad7600c5d89fe3824ffa99ec1c3eb8bf3b0501;
    bytes32 internal constant CAFE_LABEL = 0x9513447e2d376aacd434727887590dd448cda8f2d30c4ace903d31fe209f8ad8;

    address internal owner = makeAddr("owner");
    address internal stranger = makeAddr("stranger");

    ReservedNames internal names;

    function setUp() public {
        names = new ReservedNames(3, owner);
    }

    function _setReserved(string memory label, bool reserved) internal {
        string[] memory labels = new string[](1);
        labels[0] = label;
        vm.prank(owner);
        names.setReserved(labels, reserved);
    }

    function _setReservedMaxLength(uint256 maxLength) internal {
        vm.prank(owner);
        names.setReservedMaxLength(maxLength);
    }

    // Construction and owner

    function test_Construction() public {
        vm.expectEmit();
        emit ReservedNames.ReservedMaxLengthChanged(4);
        ReservedNames other = new ReservedNames(4, stranger);
        assertEq(other.reservedMaxLength(), 4);
        assertEq(other.owner(), stranger);
    }

    function test_RevertWhen_InitialOwnerIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new ReservedNames(3, address(0));
    }

    function testFuzz_RevertWhen_CallerIsNotTheOwner(address caller) public {
        vm.assume(caller != owner);
        bytes memory denied = abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller);
        string[] memory labels = new string[](1);
        labels[0] = "alice";

        vm.startPrank(caller);
        vm.expectRevert(denied);
        names.setReserved(labels, true);
        vm.expectRevert(denied);
        names.setReservedMaxLength(0);
    }

    function test_OwnershipMovesInTwoSteps() public {
        vm.prank(owner);
        names.transferOwnership(stranger);
        assertEq(names.owner(), owner);
        vm.prank(stranger);
        names.acceptOwnership();
        assertEq(names.owner(), stranger);
    }

    // By length

    function test_ShortLabelsAreReserved() public view {
        assertTrue(names.isReserved("a"));
        assertTrue(names.isReserved("ab"));
        assertTrue(names.isReserved("abc"));
        assertFalse(names.isReserved("abcd"));
        assertFalse(names.isReserved("alice"));
    }

    function test_LengthIsInCharacters() public view {
        assertTrue(names.isReserved(unicode"€€€")); // 9 bytes
        assertFalse(names.isReserved(unicode"café")); // 4 characters
    }

    function test_OwnerChangesTheLength() public {
        vm.expectEmit(address(names));
        emit ReservedNames.ReservedMaxLengthChanged(5);
        _setReservedMaxLength(5);
        assertEq(names.reservedMaxLength(), 5);
        assertTrue(names.isReserved("alice"));
        assertFalse(names.isReserved("alices"));

        _setReservedMaxLength(0);
        assertFalse(names.isReserved("a"));
    }

    function testFuzz_ReservedUpToTheLength(uint8 size, uint256 maxLength) public {
        _setReservedMaxLength(maxLength);
        bytes memory label = new bytes(size);
        for (uint256 i; i < size; ++i) {
            label[i] = "a";
        }
        assertEq(names.isReserved(string(label)), size <= maxLength);
    }

    // By list

    function test_OwnerReservesAndReleasesLabels() public {
        string[] memory labels = new string[](2);
        labels[0] = "alice";
        labels[1] = unicode"café";

        vm.expectEmit(address(names));
        emit ReservedNames.ReservedLabelChanged(ALICE_LABEL, "alice", true);
        vm.expectEmit(address(names));
        emit ReservedNames.ReservedLabelChanged(CAFE_LABEL, unicode"café", true);
        vm.prank(owner);
        names.setReserved(labels, true);
        assertTrue(names.isReserved("alice"));
        assertTrue(names.isReserved(unicode"café"));
        assertTrue(names.listed(ALICE_LABEL));
        assertFalse(names.isReserved("alicf"));

        vm.expectEmit(address(names));
        emit ReservedNames.ReservedLabelChanged(ALICE_LABEL, "alice", false);
        _setReserved("alice", false);
        assertFalse(names.isReserved("alice"));
        assertFalse(names.listed(ALICE_LABEL));
        assertTrue(names.isReserved(unicode"café"));
    }

    function test_ListAndLengthAreIndependent() public {
        _setReserved("abc", true);
        _setReserved("abc", false);
        assertTrue(names.isReserved("abc"), "reserved by its length");

        _setReserved("abc", true);
        _setReservedMaxLength(2);
        assertTrue(names.isReserved("abc"), "reserved by the list");
        assertFalse(names.isReserved("abd"));
    }

    function testFuzz_ReservesAnyValidLabel(uint256 seed, uint8 size) public {
        bytes memory label = new bytes(bound(size, 4, 255));
        for (uint256 i; i < label.length; ++i) {
            label[i] = bytes1(uint8(bound(uint256(keccak256(abi.encode(seed, i))), 0x61, 0x7A)));
        }
        assertFalse(names.isReserved(string(label)));
        _setReserved(string(label), true);
        assertTrue(names.isReserved(string(label)));
        _setReserved(string(label), false);
        assertFalse(names.isReserved(string(label)));
    }

    /// Nobody can register these, so listing one is a mistake.
    function test_RevertWhen_ALabelIsInvalid() public {
        _expectInvalid("");
        _expectInvalid("Alice");
        _expectInvalid("alice.atv");
        _expectInvalid(string(new bytes(256)));
    }

    function test_OneInvalidLabelRejectsAll() public {
        string[] memory labels = new string[](2);
        labels[0] = "alice";
        labels[1] = "Bobby";
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(ReservedNames.InvalidLabel.selector, "Bobby"));
        names.setReserved(labels, true);
        assertFalse(names.isReserved("alice"));
    }

    function _expectInvalid(string memory label) internal {
        string[] memory labels = new string[](1);
        labels[0] = label;
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(ReservedNames.InvalidLabel.selector, label));
        names.setReserved(labels, true);
    }
}
