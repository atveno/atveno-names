// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Namehash} from "../src/utils/Namehash.sol";
import {Test} from "forge-std/Test.sol";

/// Expected nodes come from EIP-137 (`eth`, `foo.eth`) and from `cast namehash`
/// (the others), not from this library.
contract NamehashTest is Test {
    bytes32 internal constant ATV_NODE = 0x6d34e6564dc2d2a58ed711a61b003d4848a663e67e48137a08f60b7c4118d4bc;

    /// Library functions are inlined here; expectRevert needs an external call.
    function namehashExternal(string calldata name) external pure returns (bytes32) {
        return Namehash.namehash(name);
    }

    function test_RootIsZero() public pure {
        assertEq(Namehash.namehash(""), bytes32(0));
    }

    function test_KnownNames() public pure {
        assertEq(Namehash.namehash("eth"), 0x93cdeb708b7545dc668eb9280176169d1c33cfd8ed6f04690a0bcc88a93fc4ae);
        assertEq(Namehash.namehash("foo.eth"), 0xde9b09fd7c5f901e23a3f19fecc54828e9c848539801e86591bd9801b019f84f);
        assertEq(Namehash.namehash("atv"), ATV_NODE);
        assertEq(Namehash.namehash("alice.atv"), 0x6195247f05cc707917bee3c5c0c5ae59cf8dbd972f7dd08ae924c294d82407f8);
        assertEq(Namehash.namehash("sub.alice.atv"), 0xff865335286942adc9d3896cd9af1dcb8df5782474cc3a9ca47246c82a647dd6);
        assertEq(Namehash.namehash("addr.reverse"), 0x91d1777781884d03a6757a803996e38de2a42967fb37eeaca72729271025a9e2);
        assertEq(
            Namehash.namehash(unicode"café.atv"), 0x9990bc245c6e769f111b815344220820fd153246141a9628cd928f591dd10c39
        );
    }

    function test_LabelhashOfAtv() public pure {
        assertEq(Namehash.labelhash("atv"), 0x44817ff67cf99a8be6ed6e37ef8b15cd1b6646a84f425b57fd4b1267dcfc24ba);
    }

    function test_DoesNotNormalise() public pure {
        assertNotEq(Namehash.namehash("ATV"), ATV_NODE);
    }

    function test_LeavesTheNameUntouched() public pure {
        string memory name = "sub.alice.atv";
        Namehash.namehash(name);
        assertEq(name, "sub.alice.atv");
    }

    function test_AcceptsTheLongestLabel() public pure {
        string memory label = _label(255);
        assertEq(
            Namehash.namehash(string.concat(label, ".atv")), keccak256(abi.encode(ATV_NODE, keccak256(bytes(label))))
        );
    }

    function test_RevertWhen_LabelIsTooLong() public {
        _expectInvalid(_label(256), 256);
        _expectInvalid(string.concat(_label(256), ".atv"), 256);
        _expectInvalid(string.concat("alice.", _label(300)), 300);
    }

    function test_RevertWhen_LabelIsEmpty() public {
        _expectInvalid(".", 0);
        _expectInvalid(".atv", 0);
        _expectInvalid("atv.", 0);
        _expectInvalid("alice..atv", 0);
    }

    function testFuzz_ChildMatchesTheDefinition(bytes32 parentNode, bytes32 labelHash) public pure {
        assertEq(Namehash.namehash(parentNode, labelHash), keccak256(abi.encodePacked(parentNode, labelHash)));
    }

    /// A dotted name hashes to the same node as walking down its labels.
    function testFuzz_DottedNameMatchesItsLabels(uint256 seed, uint8 sizeA, uint8 sizeB) public pure {
        string memory a = _randomLabel(seed, bound(sizeA, 1, 255));
        string memory b = _randomLabel(~seed, bound(sizeB, 1, 255));

        bytes32 node = Namehash.namehash(ATV_NODE, Namehash.labelhash(b));
        node = Namehash.namehash(node, Namehash.labelhash(a));
        assertEq(Namehash.namehash(string.concat(a, ".", b, ".atv")), node);
    }

    function _expectInvalid(string memory name, uint256 size) internal {
        vm.expectRevert(abi.encodeWithSelector(Namehash.InvalidLabelSize.selector, name, size));
        this.namehashExternal(name);
    }

    function _label(uint256 size) internal pure returns (string memory) {
        bytes memory label = new bytes(size);
        for (uint256 i; i < size; ++i) {
            label[i] = "a";
        }
        return string(label);
    }

    /// Any bytes except the dot.
    function _randomLabel(uint256 seed, uint256 size) internal pure returns (string memory) {
        bytes memory label = new bytes(size);
        for (uint256 i; i < size; ++i) {
            bytes1 char = bytes1(keccak256(abi.encode(seed, i)));
            label[i] = char == "." ? bytes1("-") : char;
        }
        return string(label);
    }
}
