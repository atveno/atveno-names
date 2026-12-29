// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721Enumerable} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// Uses the OpenZeppelin parts the name service is designed around (see
/// docs/design.md), so that `make check` fails if the pinned version stops
/// compiling for London or the London guard finds something in it. Version
/// 5.5.0 and later do not compile: Strings imports Bytes, which uses MCOPY.
contract OpenZeppelinUser is ERC721Enumerable, Ownable2Step, ReentrancyGuard {
    constructor(address initialOwner) ERC721("Probe", "PRB") Ownable(initialOwner) {}

    function mint(address to, uint256 tokenId) external onlyOwner nonReentrant {
        _safeMint(to, tokenId);
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        bytes memory json = abi.encodePacked('{"name":"', Strings.toString(tokenId), '"}');
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }
}

contract OpenZeppelinLondonTest is Test {
    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    OpenZeppelinUser internal token;

    function setUp() public {
        token = new OpenZeppelinUser(owner);
    }

    function test_EnumeratesTokens() public {
        vm.startPrank(owner);
        token.mint(alice, 7);
        token.mint(alice, 11);
        vm.stopPrank();

        assertEq(token.totalSupply(), 2);
        assertEq(token.balanceOf(alice), 2);
        assertEq(token.tokenOfOwnerByIndex(alice, 0), 7);
        assertEq(token.tokenOfOwnerByIndex(alice, 1), 11);
        assertEq(token.tokenByIndex(1), 11);
    }

    function test_TokenUriIsBase64Json() public {
        vm.prank(owner);
        token.mint(alice, 42);
        // base64('{"name":"42"}')
        assertEq(token.tokenURI(42), "data:application/json;base64,eyJuYW1lIjoiNDIifQ==");
    }

    function test_OwnershipTransferTakesTwoSteps() public {
        vm.prank(owner);
        token.transferOwnership(alice);
        assertEq(token.owner(), owner);
        assertEq(token.pendingOwner(), alice);

        vm.prank(alice);
        token.acceptOwnership();
        assertEq(token.owner(), alice);
    }

    function test_RevertWhen_NotOwnerMints() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        token.mint(alice, 1);
    }
}
