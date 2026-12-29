// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title ToolchainProbe
/// @notice A trivial contract that proves the toolchain: it is built, tested and
/// scanned by the London guard, and `tools/london-guard-test.sh` compiles it
/// for other EVM targets to show that the guard rejects them. It is not part of
/// the name service and is never deployed.
contract ToolchainProbe {
    /// @notice Emitted when a note is stored.
    event Noted(address indexed author, uint256 indexed index);

    /// @notice Thrown when an index has no note.
    error NoSuchNote(uint256 index);

    bytes[] private _notes;

    /// @notice Stores `data` and returns its index.
    function note(bytes calldata data) external returns (uint256 index) {
        index = _notes.length;
        _notes.push(data);
        emit Noted(msg.sender, index);
    }

    /// @notice Number of stored notes.
    function count() external view returns (uint256) {
        return _notes.length;
    }

    /// @notice The note at `index`.
    function noteAt(uint256 index) public view returns (bytes memory) {
        if (index >= _notes.length) revert NoSuchNote(index);
        return _notes[index];
    }

    /// @notice Two notes joined with a separator. Copying memory to memory is
    /// what a Cancun target compiles to `MCOPY`, so the guard test uses it.
    function joined(uint256 first, uint256 second, bytes1 separator) external view returns (bytes memory) {
        return bytes.concat(noteAt(first), separator, noteAt(second));
    }
}
