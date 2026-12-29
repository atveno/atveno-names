// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IBaseRegistrar} from "../src/registrar/IBaseRegistrar.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Test} from "forge-std/Test.sol";

contract BaseRegistrarTest is Test {
    // Literals from `cast namehash`, `cast keccak` and `cast sig`.
    bytes32 internal constant ATV_NODE = 0x6d34e6564dc2d2a58ed711a61b003d4848a663e67e48137a08f60b7c4118d4bc;
    bytes32 internal constant ALICE_ATV_NODE = 0x6195247f05cc707917bee3c5c0c5ae59cf8dbd972f7dd08ae924c294d82407f8;
    uint256 internal constant ALICE_ID = uint256(0x9c0257114eb9399a2985f8e75dad7600c5d89fe3824ffa99ec1c3eb8bf3b0501);
    uint256 internal constant CAFE_ID = uint256(0x9513447e2d376aacd434727887590dd448cda8f2d30c4ace903d31fe209f8ad8);
    bytes4 internal constant RECLAIM_ID = 0x28ed4f6c;

    uint256 internal constant GRACE = 90 days;
    uint256 internal constant YEAR = 365 days;
    uint256 internal constant START = 1_700_000_000;

    address internal owner = makeAddr("owner");
    address internal controller = makeAddr("controller");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal stranger = makeAddr("stranger");

    NameRegistry internal registry;
    BaseRegistrar internal registrar;

    function setUp() public {
        vm.warp(START);
        registry = new NameRegistry(address(this));
        registrar = new BaseRegistrar(registry, ATV_NODE, owner, "Atveno Names", "ATVN");
        registry.setSubnodeOwner(bytes32(0), keccak256("atv"), address(registrar));
        vm.prank(owner);
        registrar.addController(controller);
    }

    function _register(string memory label, address to, uint256 duration) internal returns (uint256) {
        vm.prank(controller);
        return registrar.register(label, to, duration);
    }

    // Construction and owner

    function test_Construction() public view {
        assertEq(address(registrar.ens()), address(registry));
        assertEq(registrar.baseNode(), ATV_NODE);
        assertEq(registrar.owner(), owner);
        assertEq(registrar.name(), "Atveno Names");
        assertEq(registrar.symbol(), "ATVN");
        assertEq(registrar.GRACE_PERIOD(), GRACE);
        assertEq(registrar.totalSupply(), 0);
    }

    function test_RevertWhen_InitialOwnerIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new BaseRegistrar(registry, ATV_NODE, address(0), "Atveno Names", "ATVN");
    }

    function test_OwnershipMovesInTwoSteps() public {
        vm.prank(owner);
        registrar.transferOwnership(bob);
        assertEq(registrar.owner(), owner);
        assertEq(registrar.pendingOwner(), bob);
        vm.prank(bob);
        registrar.acceptOwnership();
        assertEq(registrar.owner(), bob);
    }

    function test_OwnerManagesControllers() public {
        vm.expectEmit(address(registrar));
        emit IBaseRegistrar.ControllerAdded(bob);
        vm.prank(owner);
        registrar.addController(bob);
        assertTrue(registrar.controllers(bob));

        vm.expectEmit(address(registrar));
        emit IBaseRegistrar.ControllerRemoved(bob);
        vm.prank(owner);
        registrar.removeController(bob);
        assertFalse(registrar.controllers(bob));
    }

    function test_RevertWhen_StrangerManagesControllers() public {
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        registrar.addController(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        registrar.removeController(controller);
    }

    function test_OwnerSetsTheTopLevelResolver() public {
        address resolver = makeAddr("resolver");
        vm.prank(owner);
        registrar.setResolver(resolver);
        assertEq(registry.resolver(ATV_NODE), resolver);

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        registrar.setResolver(stranger);
    }

    function test_SupportsInterfaces() public view {
        assertTrue(registrar.supportsInterface(0x01ffc9a7)); // ERC-165
        assertTrue(registrar.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(registrar.supportsInterface(0x5b5e139f)); // ERC-721 metadata
        assertTrue(registrar.supportsInterface(0x780e9d63)); // ERC-721 enumerable
        assertTrue(registrar.supportsInterface(RECLAIM_ID));
        assertFalse(registrar.supportsInterface(0xffffffff));
        assertFalse(registrar.supportsInterface(0x00000000));
    }

    // Registration

    function test_Register() public {
        vm.expectEmit(address(registrar));
        emit IERC721.Transfer(address(0), alice, ALICE_ID);
        vm.expectEmit(address(registrar));
        emit IBaseRegistrar.NameRegistered(ALICE_ID, alice, START + YEAR);
        uint256 expires = _register("alice", alice, YEAR);

        assertEq(expires, START + YEAR);
        assertEq(registrar.nameExpires(ALICE_ID), START + YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registrar.labelOf(ALICE_ID), "alice");
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertFalse(registrar.available(ALICE_ID));
    }

    function test_StoresUnicodeLabels() public {
        _register(unicode"café", alice, YEAR);
        assertEq(registrar.labelOf(CAFE_ID), unicode"café");
        assertEq(registrar.ownerOf(CAFE_ID), alice);
    }

    function test_EnumerationListsEveryName() public {
        _register("alice", alice, YEAR);
        _register(unicode"café", alice, YEAR);
        _register("bob", bob, YEAR);

        assertEq(registrar.totalSupply(), 3);
        assertEq(registrar.balanceOf(alice), 2);
        assertEq(registrar.labelOf(registrar.tokenOfOwnerByIndex(alice, 0)), "alice");
        assertEq(registrar.labelOf(registrar.tokenOfOwnerByIndex(alice, 1)), unicode"café");
        assertEq(registrar.labelOf(registrar.tokenOfOwnerByIndex(bob, 0)), "bob");
        assertEq(registrar.labelOf(registrar.tokenByIndex(2)), "bob");
    }

    function test_NeverRegisteredNameIsAvailable() public view {
        assertTrue(registrar.available(ALICE_ID));
        assertEq(registrar.nameExpires(ALICE_ID), 0);
        assertEq(registrar.labelOf(ALICE_ID), "");
    }

    function test_RevertWhen_NotController() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotController.selector, stranger));
        registrar.register("alice", stranger, YEAR);

        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotController.selector, owner));
        registrar.register("alice", owner, YEAR);
    }

    function test_RevertWhen_ControllerWasRemoved() public {
        vm.prank(owner);
        registrar.removeController(controller);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotController.selector, controller));
        registrar.register("alice", alice, YEAR);
    }

    function test_RevertWhen_RegistrarDoesNotOwnTheTopLevelNode() public {
        BaseRegistrar other = new BaseRegistrar(registry, ATV_NODE, owner, "Atveno Names", "ATVN");
        vm.prank(owner);
        other.addController(controller);
        vm.startPrank(controller);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        other.register("alice", alice, YEAR);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        other.renew(ALICE_ID, YEAR);
    }

    function test_RevertWhen_ReclaimWhileNotLive() public {
        _register("alice", alice, YEAR);
        vm.prank(address(registrar));
        registry.setOwner(ATV_NODE, stranger);
        vm.prank(alice);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        registrar.reclaim(ALICE_ID, alice);
    }

    function test_RevertWhen_DurationIsZero() public {
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, 0));
        registrar.register("alice", alice, 0);
    }

    function test_RevertWhen_ExpiryWouldOverflowWithTheGracePeriod() public {
        uint256 tooLong = type(uint256).max - GRACE - START + 1;
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, tooLong));
        registrar.register("alice", alice, tooLong);

        // The longest duration still leaves `available` computable.
        uint256 longest = tooLong - 1;
        assertEq(_register("alice", alice, longest), type(uint256).max - GRACE);
        assertFalse(registrar.available(ALICE_ID));
    }

    function test_RevertWhen_NameIsRegistered() public {
        _register("alice", alice, YEAR);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameNotAvailable.selector, ALICE_ID));
        registrar.register("alice", bob, YEAR);
    }

    function test_NameIsHeldThroughTheGracePeriod() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR + GRACE);
        assertFalse(registrar.available(ALICE_ID));
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameNotAvailable.selector, ALICE_ID));
        registrar.register("alice", bob, YEAR);

        vm.warp(START + YEAR + GRACE + 1);
        assertTrue(registrar.available(ALICE_ID));
    }

    function test_RegisterAgainAfterTheGracePeriod() public {
        _register("alice", alice, YEAR);
        uint256 later = START + YEAR + GRACE + 1;
        vm.warp(later);

        vm.expectEmit(address(registrar));
        emit IERC721.Transfer(alice, address(0), ALICE_ID);
        vm.expectEmit(address(registrar));
        emit IERC721.Transfer(address(0), bob, ALICE_ID);
        _register("alice", bob, YEAR);

        assertEq(registrar.ownerOf(ALICE_ID), bob);
        assertEq(registrar.nameExpires(ALICE_ID), later + YEAR);
        assertEq(registrar.labelOf(ALICE_ID), "alice");
        assertEq(registry.owner(ALICE_ATV_NODE), bob);
        assertEq(registrar.balanceOf(alice), 0);
        assertEq(registrar.balanceOf(bob), 1);
        assertEq(registrar.totalSupply(), 1);
    }

    function test_RegisterAgainClearsAnOldApproval() public {
        _register("alice", alice, YEAR);
        vm.prank(alice);
        registrar.approve(stranger, ALICE_ID);
        vm.warp(START + YEAR + GRACE + 1);
        _register("alice", bob, YEAR);

        assertEq(registrar.getApproved(ALICE_ID), address(0));
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, stranger, ALICE_ID));
        registrar.transferFrom(bob, stranger, ALICE_ID);
    }

    // Expiry

    function test_ExpiresAtItsExpiryTime() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR - 1);
        assertEq(registrar.ownerOf(ALICE_ID), alice);

        vm.warp(START + YEAR);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.ownerOf(ALICE_ID);
        // The token stays with its holder until someone registers it again.
        assertEq(registrar.balanceOf(alice), 1);
        assertEq(registrar.tokenOfOwnerByIndex(alice, 0), ALICE_ID);
    }

    function test_OwnerOfUnknownTokenReverts() public {
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, ALICE_ID));
        registrar.ownerOf(ALICE_ID);
    }

    function test_RevertWhen_TransferringOrApprovingAnUnknownToken() public {
        vm.startPrank(alice);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, ALICE_ID));
        registrar.transferFrom(alice, bob, ALICE_ID);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, ALICE_ID));
        registrar.approve(bob, ALICE_ID);
    }

    function test_RevertWhen_TransferringAnExpiredName() public {
        _register("alice", alice, YEAR);
        vm.prank(alice);
        registrar.setApprovalForAll(stranger, true);
        vm.warp(START + YEAR);

        vm.startPrank(alice);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.transferFrom(alice, bob, ALICE_ID);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.safeTransferFrom(alice, bob, ALICE_ID);
        vm.stopPrank();

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.transferFrom(alice, bob, ALICE_ID);
    }

    function test_RevertWhen_ApprovingAnExpiredName() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.approve(bob, ALICE_ID);
    }

    // Renewal

    function test_Renew() public {
        _register("alice", alice, YEAR);
        vm.expectEmit(address(registrar));
        emit IBaseRegistrar.NameRenewed(ALICE_ID, START + 2 * YEAR);
        vm.prank(controller);
        assertEq(registrar.renew(ALICE_ID, YEAR), START + 2 * YEAR);
        assertEq(registrar.nameExpires(ALICE_ID), START + 2 * YEAR);
    }

    function test_RenewInTheGracePeriodRestoresTheName() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR + GRACE);
        vm.prank(controller);
        // Renewal counts from the old expiry, not from now.
        assertEq(registrar.renew(ALICE_ID, YEAR), START + 2 * YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    function test_RevertWhen_RenewingAfterTheGracePeriod() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR + GRACE + 1);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.renew(ALICE_ID, YEAR);
    }

    function test_RevertWhen_RenewingANameNeverRegistered() public {
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.renew(ALICE_ID, YEAR);
    }

    function test_RevertWhen_RenewalIsInvalid() public {
        _register("alice", alice, YEAR);
        vm.startPrank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, 0));
        registrar.renew(ALICE_ID, 0);

        uint256 tooLong = type(uint256).max - GRACE - (START + YEAR) + 1;
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, tooLong));
        registrar.renew(ALICE_ID, tooLong);
        vm.stopPrank();

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotController.selector, stranger));
        registrar.renew(ALICE_ID, YEAR);
    }

    // Transfers and reclaim

    function test_TransferKeepsTheRegistryOwnerUntilReclaimed() public {
        _register("alice", alice, YEAR);
        vm.prank(alice);
        registrar.transferFrom(alice, bob, ALICE_ID);
        assertEq(registrar.ownerOf(ALICE_ID), bob);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);

        vm.prank(bob);
        registrar.reclaim(ALICE_ID, bob);
        assertEq(registry.owner(ALICE_ATV_NODE), bob);
    }

    function test_ApprovedAddressesCanReclaim() public {
        _register("alice", alice, YEAR);
        address operator = makeAddr("operator");
        vm.startPrank(alice);
        registrar.approve(bob, ALICE_ID);
        registrar.setApprovalForAll(operator, true);
        vm.stopPrank();

        vm.prank(bob);
        registrar.reclaim(ALICE_ID, bob);
        assertEq(registry.owner(ALICE_ATV_NODE), bob);
        vm.prank(operator);
        registrar.reclaim(ALICE_ID, operator);
        assertEq(registry.owner(ALICE_ATV_NODE), operator);
    }

    function test_RevertWhen_StrangerReclaims() public {
        _register("alice", alice, YEAR);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotAuthorised.selector, ALICE_ID, stranger));
        registrar.reclaim(ALICE_ID, stranger);
    }

    function test_RevertWhen_ReclaimingAnExpiredName() public {
        _register("alice", alice, YEAR);
        vm.warp(START + YEAR);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.reclaim(ALICE_ID, alice);
    }

    // Any label, duration and moment

    function testFuzz_Register(string calldata label, address registrant, uint256 duration) public {
        vm.assume(registrant != address(0));
        duration = bound(duration, 1, type(uint256).max - GRACE - START);
        uint256 id = uint256(keccak256(bytes(label)));

        assertEq(_register(label, registrant, duration), START + duration);
        assertEq(registrar.nameExpires(id), START + duration);
        assertEq(registrar.ownerOf(id), registrant);
        assertEq(registrar.labelOf(id), label);
        // The registry reads a node that it owns itself as having no owner.
        address nodeOwner = registrant == address(registry) ? address(0) : registrant;
        assertEq(registry.owner(keccak256(abi.encodePacked(ATV_NODE, id))), nodeOwner);
        assertFalse(registrar.available(id));
    }

    function testFuzz_ExpiryAndGraceBoundaries(uint256 duration) public {
        duration = bound(duration, 1, 100 * YEAR);
        uint256 expires = _register("alice", alice, duration);

        vm.warp(expires - 1);
        _assertActive(alice);
        vm.warp(expires);
        _assertInGrace();
        vm.warp(expires + GRACE);
        _assertInGrace();
        vm.warp(expires + GRACE + 1);
        _assertFree();
    }

    function testFuzz_StateAtAnyMoment(uint256 duration, uint256 elapsed) public {
        duration = bound(duration, 1, 10 * YEAR);
        elapsed = bound(elapsed, 0, duration + 2 * GRACE);
        _register("alice", alice, duration);

        vm.warp(START + elapsed);
        if (elapsed < duration) _assertActive(alice);
        else if (elapsed <= duration + GRACE) _assertInGrace();
        else _assertFree();
    }

    function testFuzz_RenewCountsFromTheOldExpiry(uint256 duration, uint256 elapsed, uint256 extension) public {
        duration = bound(duration, 1, 10 * YEAR);
        elapsed = bound(elapsed, 0, duration + GRACE);
        extension = bound(extension, 1, 10 * YEAR);
        uint256 expires = _register("alice", alice, duration);

        vm.warp(START + elapsed);
        vm.prank(controller);
        assertEq(registrar.renew(ALICE_ID, extension), expires + extension);
        assertEq(registrar.nameExpires(ALICE_ID), expires + extension);
        // A renewal shorter than the time since expiry does not bring the name back.
        if (expires + extension > block.timestamp) _assertActive(alice);
        else _assertInGrace();
    }

    function testFuzz_RegisterAgainAfterTheGracePeriod(uint256 duration, uint256 wait, uint256 newDuration) public {
        duration = bound(duration, 1, 10 * YEAR);
        wait = bound(wait, 1, 10 * YEAR);
        newDuration = bound(newDuration, 1, 10 * YEAR);
        uint256 expires = _register("alice", alice, duration);

        vm.warp(expires + GRACE + wait);
        assertEq(_register("alice", bob, newDuration), block.timestamp + newDuration);
        _assertActive(bob);
        assertEq(registry.owner(ALICE_ATV_NODE), bob);
        assertEq(registrar.balanceOf(alice), 0);
        assertEq(registrar.totalSupply(), 1);
    }

    function testFuzz_RevertWhen_ExpiryWouldOverflow(uint256 duration, uint256 excess) public {
        uint256 max = type(uint256).max - GRACE;
        excess = bound(excess, max - START + 1, type(uint256).max);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, excess));
        registrar.register("alice", alice, excess);

        duration = bound(duration, 1, max - START);
        uint256 expires = _register("alice", alice, duration);
        excess = bound(excess, max - expires + 1, type(uint256).max);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.InvalidDuration.selector, excess));
        registrar.renew(ALICE_ID, excess);
    }

    // `alice` can be used by `holder`, and nobody can register it.
    function _assertActive(address holder) internal {
        assertEq(registrar.ownerOf(ALICE_ID), holder);
        assertFalse(registrar.available(ALICE_ID));
        _expectNotAvailable();

        uint256 snapshot = vm.snapshotState();
        vm.prank(holder);
        registrar.transferFrom(holder, stranger, ALICE_ID);
        assertEq(registrar.ownerOf(ALICE_ID), stranger);
        assertTrue(vm.revertToState(snapshot));
    }

    // `alice` is frozen: only a renewal is possible.
    function _assertInGrace() internal {
        _expectFrozen();
        assertFalse(registrar.available(ALICE_ID));
        _expectNotAvailable();

        uint256 snapshot = vm.snapshotState();
        vm.prank(controller);
        registrar.renew(ALICE_ID, YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertTrue(vm.revertToState(snapshot));
    }

    // `alice` can no longer be renewed, but anyone can have it registered.
    function _assertFree() internal {
        _expectFrozen();
        assertTrue(registrar.available(ALICE_ID));
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        registrar.renew(ALICE_ID, YEAR);

        uint256 snapshot = vm.snapshotState();
        _register("alice", bob, YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), bob);
        assertTrue(vm.revertToState(snapshot));
    }

    function _expectFrozen() internal {
        bytes memory expired = abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID);
        vm.expectRevert(expired);
        registrar.ownerOf(ALICE_ID);
        vm.startPrank(alice);
        vm.expectRevert(expired);
        registrar.transferFrom(alice, bob, ALICE_ID);
        vm.expectRevert(expired);
        registrar.approve(bob, ALICE_ID);
        vm.expectRevert(expired);
        registrar.reclaim(ALICE_ID, alice);
        vm.stopPrank();
    }

    function _expectNotAvailable() internal {
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameNotAvailable.selector, ALICE_ID));
        registrar.register("alice", bob, YEAR);
    }
}
