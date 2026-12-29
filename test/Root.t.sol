// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {INameRegistry} from "../src/registry/INameRegistry.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {Controllable} from "../src/root/Controllable.sol";
import {Root} from "../src/root/Root.sol";
import {Namehash} from "../src/utils/Namehash.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Test} from "forge-std/Test.sol";

contract RootTest is Test {
    bytes32 internal constant ROOT_NODE = bytes32(0);
    bytes32 internal constant ATV_LABEL = keccak256("atv");

    address internal owner = makeAddr("owner");
    address internal controller = makeAddr("controller");
    address internal registrar = makeAddr("registrar");
    address internal stranger = makeAddr("stranger");

    bytes32 internal atvNode = Namehash.namehash("atv");
    NameRegistry internal registry;
    Root internal root;

    /// The order a deployment uses: the deployer owns the root node until Root
    /// exists, then hands it over.
    function setUp() public {
        registry = new NameRegistry(address(this));
        root = new Root(registry, owner);
        registry.setOwner(ROOT_NODE, address(root));
        vm.prank(owner);
        root.setController(controller, true);
    }

    function test_Construction() public view {
        assertEq(address(root.ens()), address(registry));
        assertEq(root.owner(), owner);
        assertEq(registry.owner(ROOT_NODE), address(root));
    }

    function test_RevertWhen_InitialOwnerIsZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new Root(registry, address(0));
    }

    function test_DeployerLosesTheRootNode() public {
        vm.expectRevert(abi.encodeWithSelector(NameRegistry.Unauthorised.selector, ROOT_NODE, address(this)));
        registry.setSubnodeOwner(ROOT_NODE, ATV_LABEL, address(this));
    }

    // Assigning top-level names

    function test_ControllerAssignsATopLevelName() public {
        vm.expectEmit(address(registry));
        emit INameRegistry.NewOwner(ROOT_NODE, ATV_LABEL, registrar);
        vm.prank(controller);
        root.setSubnodeOwner(ATV_LABEL, registrar);
        assertEq(registry.owner(atvNode), registrar);
    }

    function test_OwnerIsNotAControllerUntilAppointed() public {
        vm.startPrank(owner);
        vm.expectRevert(abi.encodeWithSelector(Controllable.NotController.selector, owner));
        root.setSubnodeOwner(ATV_LABEL, registrar);

        root.setController(owner, true);
        root.setSubnodeOwner(ATV_LABEL, registrar);
        assertEq(registry.owner(atvNode), registrar);
    }

    function test_DismissedControllerLosesAccess() public {
        vm.expectEmit(address(root));
        emit Controllable.ControllerChanged(controller, false);
        vm.prank(owner);
        root.setController(controller, false);
        assertFalse(root.controllers(controller));

        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(Controllable.NotController.selector, controller));
        root.setSubnodeOwner(ATV_LABEL, registrar);
    }

    // Locking

    function test_UnlockedNameCanBeReassigned() public {
        vm.startPrank(controller);
        root.setSubnodeOwner(ATV_LABEL, registrar);
        root.setSubnodeOwner(ATV_LABEL, stranger);
        assertEq(registry.owner(atvNode), stranger);
    }

    function test_LockedNameCannotBeReassigned() public {
        vm.prank(controller);
        root.setSubnodeOwner(ATV_LABEL, registrar);

        assertFalse(root.locked(ATV_LABEL));
        vm.expectEmit(address(root));
        emit Root.TLDLocked(ATV_LABEL);
        vm.prank(owner);
        root.lock(ATV_LABEL);
        assertTrue(root.locked(ATV_LABEL));

        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(Root.TopLevelNameLocked.selector, ATV_LABEL));
        root.setSubnodeOwner(ATV_LABEL, stranger);
        assertEq(registry.owner(atvNode), registrar);

        // Other names are unaffected, and the owner of the locked one keeps it.
        vm.prank(controller);
        root.setSubnodeOwner(keccak256("reverse"), registrar);
        vm.prank(registrar);
        registry.setSubnodeOwner(atvNode, keccak256("alice"), stranger);
        assertEq(registry.owner(Namehash.namehash("alice.atv")), stranger);
    }

    // Owner-only functions

    function test_OwnerSetsTheRootResolver() public {
        address resolver = makeAddr("resolver");
        vm.prank(owner);
        root.setResolver(resolver);
        assertEq(registry.resolver(ROOT_NODE), resolver);
    }

    function testFuzz_RevertWhen_CallerIsNotTheOwner(address caller) public {
        vm.assume(caller != owner);
        bytes memory denied = abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, caller);

        vm.startPrank(caller);
        vm.expectRevert(denied);
        root.setController(caller, true);
        vm.expectRevert(denied);
        root.lock(ATV_LABEL);
        vm.expectRevert(denied);
        root.setResolver(caller);
        vm.expectRevert(denied);
        root.transferOwnership(caller);
    }

    function test_OwnershipMovesInTwoSteps() public {
        vm.prank(owner);
        root.transferOwnership(stranger);
        assertEq(root.owner(), owner);

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        root.lock(ATV_LABEL);

        vm.prank(stranger);
        root.acceptOwnership();
        assertEq(root.owner(), stranger);

        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, owner));
        root.lock(ATV_LABEL);
    }

    // Compatibility with ENS

    function test_SupportsOnlyERC165() public view {
        assertTrue(root.supportsInterface(type(IERC165).interfaceId));
        assertFalse(root.supportsInterface(0xffffffff));
    }

    function test_SelectorsAndTopicsAreThoseOfENS() public pure {
        assertEq(Root.setSubnodeOwner.selector, bytes4(0x8cb8ecec));
        assertEq(Root.setResolver.selector, bytes4(0x4e543b26));
        assertEq(Root.lock.selector, bytes4(0x01670ba9));
        assertEq(Controllable.setController.selector, bytes4(0xe0dba60f));
        assertEq(Root.TLDLocked.selector, bytes32(0x1764176cfa565853ba1ded547a830a9f9bff95231ef6fd228b3ddd6175777569));
        assertEq(
            Controllable.ControllerChanged.selector,
            bytes32(0x4c97694570a07277810af7e5669ffd5f6a2d6b74b6e9a274b8b870fd5114cf87)
        );
    }
}
