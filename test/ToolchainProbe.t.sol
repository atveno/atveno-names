// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ToolchainProbe} from "../src/ToolchainProbe.sol";
import {Test} from "forge-std/Test.sol";

contract ToolchainProbeTest is Test {
    ToolchainProbe internal probe;

    function setUp() public {
        probe = new ToolchainProbe();
    }

    function test_StoresAndReadsNotes() public {
        assertEq(probe.count(), 0);

        vm.expectEmit(true, true, false, false, address(probe));
        emit ToolchainProbe.Noted(address(this), 0);
        assertEq(probe.note("atveno"), 0);
        assertEq(probe.note("names"), 1);

        assertEq(probe.count(), 2);
        assertEq(probe.noteAt(0), bytes("atveno"));
        assertEq(probe.noteAt(1), bytes("names"));
    }

    function test_JoinsNotes() public {
        probe.note("atveno");
        probe.note("atv");
        assertEq(probe.joined(0, 1, "."), bytes("atveno.atv"));
    }

    function test_RevertWhen_NoteIsMissing() public {
        vm.expectRevert(abi.encodeWithSelector(ToolchainProbe.NoSuchNote.selector, 0));
        probe.noteAt(0);
    }

    function testFuzz_RoundTrip(bytes calldata data) public {
        uint256 index = probe.note(data);
        assertEq(probe.noteAt(index), data);
    }

    /// The test EVM must be London too, so that tests fail on anything Atveno
    /// would reject: BASEFEE (London) runs, PUSH0 (Shanghai) does not.
    function test_RunsOnLondon() public {
        // BASEFEE, POP, STOP
        address basefee = address(0xA7);
        vm.etch(basefee, hex"485000");
        (bool ok,) = basefee.call{gas: 100_000}("");
        assertTrue(ok, "BASEFEE failed: the test EVM is older than London");

        // PUSH0, POP, STOP
        address push0 = address(0xA8);
        vm.etch(push0, hex"5f5000");
        (ok,) = push0.call{gas: 100_000}("");
        assertFalse(ok, "PUSH0 ran: the test EVM is newer than London");
    }
}
