// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Label} from "../src/utils/Label.sol";
import {Test} from "forge-std/Test.sol";

contract LabelTest is Test {
    /// Every ASCII character that ens-normalize 1.11.1, the reference
    /// implementation of ENSIP-15, leaves in a name.
    bytes internal constant ALLOWED_ASCII = "$-0123456789_abcdefghijklmnopqrstuvwxyz";

    // Length

    function test_LengthCountsCharactersNotBytes() public pure {
        assertEq(Label.length(""), 0);
        assertEq(Label.length("a"), 1);
        assertEq(Label.length("alice"), 5);
        assertEq(Label.length(unicode"é"), 1); // 2 bytes
        assertEq(Label.length(unicode"€"), 1); // 3 bytes
        assertEq(Label.length(unicode"😀"), 1); // 4 bytes
        assertEq(Label.length(unicode"café"), 4);
        assertEq(Label.length(unicode"a€😀é"), 4);
    }

    function test_LengthCountsCodePointsNotGlyphs() public pure {
        // "e" and a combining acute accent; a flag is two regional indicators.
        assertEq(Label.length(string(hex"65cc81")), 2);
        assertEq(Label.length(unicode"🇫🇷"), 2);
    }

    function test_StrayContinuationBytesDoNotCount() public pure {
        assertEq(Label.length(string(bytes(hex"8080bfbf"))), 0);
        assertEq(Label.length(string(bytes(hex"618080808080"))), 1);
    }

    function testFuzz_LengthOfValidUTF8(uint256 seed, uint8 count) public pure {
        bytes memory label;
        for (uint256 i; i < count; ++i) {
            label = bytes.concat(label, _encode(_codePoint(uint256(keccak256(abi.encode(seed, i))))));
        }
        assertEq(Label.length(string(label)), count);
        assertEq(_strlenOfENS(label), count);
    }

    // Validity

    function test_AcceptsWhatMayBeNormalised() public pure {
        assertTrue(Label.isValid("a"));
        assertTrue(Label.isValid("alice"));
        assertTrue(Label.isValid("0123456789"));
        assertTrue(Label.isValid("_a-b"));
        assertTrue(Label.isValid("$a"));
        assertTrue(Label.isValid(unicode"café"));
        assertTrue(Label.isValid(unicode"😀"));
    }

    function test_SizeLimits() public pure {
        assertFalse(Label.isValid(""));
        assertTrue(Label.isValid(_repeat("a", 255)));
        assertFalse(Label.isValid(_repeat("a", 256)));
        // The limit is in bytes: 128 characters of two bytes are too many.
        assertTrue(Label.isValid(_repeat(unicode"é", 127)));
        assertFalse(Label.isValid(_repeat(unicode"é", 128)));
    }

    function test_RefusesLookAlikesInASCII() public pure {
        assertFalse(Label.isValid("Alice"));
        assertFalse(Label.isValid("alice "));
        assertFalse(Label.isValid(" alice"));
        assertFalse(Label.isValid("al\x00ice"));
        assertFalse(Label.isValid("alice\n"));
        assertFalse(Label.isValid("alice.atv"));
    }

    function test_EveryByte() public pure {
        for (uint256 value; value < 256; ++value) {
            // The loop bound keeps it in range.
            // forge-lint: disable-next-line(unsafe-typecast)
            bytes1 char = bytes1(uint8(value));
            assertEq(Label.isValid(string(abi.encodePacked(char))), value >= 0x80 || _isAllowedASCII(char));
        }
    }

    function testFuzz_OneForbiddenByteIsEnough(uint8 size, uint256 position, uint8 value) public pure {
        bytes memory label = bytes(_repeat("a", bound(size, 1, 255)));
        assertTrue(Label.isValid(string(label)));

        bytes1 char = bytes1(value % 0x80);
        vm.assume(!_isAllowedASCII(char));
        label[position % label.length] = char;
        assertFalse(Label.isValid(string(label)));
    }

    function test_DoesNotNormalise() public pure {
        // None is a normalised label, but telling so takes the whole of ENSIP-15.
        assertTrue(Label.isValid(unicode"É"));
        assertTrue(Label.isValid("a_b"));
        assertTrue(Label.isValid(string(bytes(hex"616c696365c2a0")))); // no-break space
    }

    function _isAllowedASCII(bytes1 char) internal pure returns (bool) {
        for (uint256 i; i < ALLOWED_ASCII.length; ++i) {
            if (char == ALLOWED_ASCII[i]) return true;
        }
        return false;
    }

    function _repeat(string memory part, uint256 times) internal pure returns (string memory result) {
        for (uint256 i; i < times; ++i) {
            result = string.concat(result, part);
        }
    }

    /// Any code point, with every encoded size equally likely; no surrogates.
    function _codePoint(uint256 random) internal pure returns (uint256) {
        uint256 size = random % 4;
        random >>= 2;
        if (size == 0) return bound(random, 0, 0x7F);
        if (size == 1) return bound(random, 0x80, 0x7FF);
        if (size == 3) return bound(random, 0x10000, 0x10FFFF);
        uint256 point = bound(random, 0x800, 0xFFFF);
        return point >= 0xD800 && point <= 0xDFFF ? 0x20AC : point;
    }

    /// UTF-8, from the table in RFC 3629.
    // Each value is masked or bounded to one byte.
    // forge-lint: disable-start(unsafe-typecast)
    function _encode(uint256 point) internal pure returns (bytes memory) {
        if (point < 0x80) return abi.encodePacked(uint8(point));
        bytes1 last = bytes1(uint8(0x80 | (point & 0x3F)));
        if (point < 0x800) return abi.encodePacked(uint8(0xC0 | (point >> 6)), last);
        bytes1 third = bytes1(uint8(0x80 | ((point >> 6) & 0x3F)));
        if (point < 0x10000) return abi.encodePacked(uint8(0xE0 | (point >> 12)), third, last);
        return abi.encodePacked(uint8(0xF0 | (point >> 18)), uint8(0x80 | ((point >> 12) & 0x3F)), third, last);
    }

    // forge-lint: disable-end(unsafe-typecast)

    /// The algorithm of `StringUtils.strlen` in ens-contracts v1.7.0.
    function _strlenOfENS(bytes memory label) internal pure returns (uint256 count) {
        for (uint256 i; i < label.length; ++count) {
            bytes1 b = label[i];
            if (b < 0x80) i += 1;
            else if (b < 0xE0) i += 2;
            else if (b < 0xF0) i += 3;
            else if (b < 0xF8) i += 4;
            else if (b < 0xFC) i += 5;
            else i += 6;
        }
    }
}
