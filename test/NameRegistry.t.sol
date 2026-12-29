// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {INameRegistry} from "../src/registry/INameRegistry.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {Namehash} from "../src/utils/Namehash.sol";
import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";

contract NameRegistryTest is Test {
    bytes32 internal constant ROOT = bytes32(0);
    bytes32 internal constant ATV_LABEL = keccak256("atv");
    bytes32 internal constant ALICE_LABEL = keccak256("alice");

    address internal rootOwner = makeAddr("rootOwner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal operator = makeAddr("operator");
    address internal resolver = makeAddr("resolver");

    bytes32 internal atvNode = Namehash.namehash("atv");
    bytes32 internal aliceNode = Namehash.namehash("alice.atv");
    NameRegistry internal registry;

    /// rootOwner owns the root and `atv`; alice owns `alice.atv`.
    function setUp() public {
        registry = new NameRegistry(rootOwner);
        vm.startPrank(rootOwner);
        registry.setSubnodeOwner(ROOT, ATV_LABEL, rootOwner);
        registry.setSubnodeOwner(atvNode, ALICE_LABEL, alice);
        vm.stopPrank();
    }

    // Construction

    function test_ConstructorSetsTheRootOwner() public {
        vm.expectEmit();
        emit INameRegistry.Transfer(ROOT, bob);
        NameRegistry fresh = new NameRegistry(bob);

        assertEq(fresh.owner(ROOT), bob);
        assertTrue(fresh.recordExists(ROOT));
    }

    function test_RevertWhen_RootOwnerIsZero() public {
        vm.expectRevert(NameRegistry.ZeroRootOwner.selector);
        new NameRegistry(address(0));
    }

    function test_UnknownNodeIsEmpty() public view {
        bytes32 node = Namehash.namehash("nobody.atv");
        assertEq(registry.owner(node), address(0));
        assertEq(registry.resolver(node), address(0));
        assertEq(registry.ttl(node), 0);
        assertFalse(registry.recordExists(node));
    }

    // Changes by the owner

    function test_SetOwner() public {
        vm.expectEmit(address(registry));
        emit INameRegistry.Transfer(aliceNode, bob);
        vm.prank(alice);
        registry.setOwner(aliceNode, bob);
        assertEq(registry.owner(aliceNode), bob);

        vm.prank(alice);
        _expectUnauthorised(aliceNode, alice);
        registry.setOwner(aliceNode, alice);
    }

    function test_SetSubnodeOwnerCreatesAndReturnsTheSubnode() public {
        bytes32 expected = Namehash.namehash("sub.alice.atv");
        assertFalse(registry.recordExists(expected));

        vm.expectEmit(address(registry));
        emit INameRegistry.NewOwner(aliceNode, keccak256("sub"), bob);
        vm.prank(alice);
        bytes32 subnode = registry.setSubnodeOwner(aliceNode, keccak256("sub"), bob);

        assertEq(subnode, expected);
        assertEq(registry.owner(subnode), bob);
        assertTrue(registry.recordExists(subnode));
    }

    function test_SetResolver() public {
        vm.expectEmit(address(registry));
        emit INameRegistry.NewResolver(aliceNode, resolver);
        vm.prank(alice);
        registry.setResolver(aliceNode, resolver);
        assertEq(registry.resolver(aliceNode), resolver);
    }

    function test_SetTTL() public {
        vm.expectEmit(address(registry));
        emit INameRegistry.NewTTL(aliceNode, 3600);
        vm.prank(alice);
        registry.setTTL(aliceNode, 3600);
        assertEq(registry.ttl(aliceNode), 3600);
    }

    function test_SetRecord() public {
        vm.expectEmit(address(registry));
        emit INameRegistry.Transfer(aliceNode, bob);
        vm.expectEmit(address(registry));
        emit INameRegistry.NewResolver(aliceNode, resolver);
        vm.expectEmit(address(registry));
        emit INameRegistry.NewTTL(aliceNode, 60);
        vm.prank(alice);
        registry.setRecord(aliceNode, bob, resolver, 60);

        _assertRecord(aliceNode, bob, resolver, 60);
    }

    function test_SetSubnodeRecord() public {
        bytes32 subnode = Namehash.namehash("sub.alice.atv");
        vm.expectEmit(address(registry));
        emit INameRegistry.NewOwner(aliceNode, keccak256("sub"), bob);
        vm.expectEmit(address(registry));
        emit INameRegistry.NewResolver(subnode, resolver);
        vm.expectEmit(address(registry));
        emit INameRegistry.NewTTL(subnode, 60);
        vm.prank(alice);
        registry.setSubnodeRecord(aliceNode, keccak256("sub"), bob, resolver, 60);

        _assertRecord(subnode, bob, resolver, 60);
        _assertRecord(aliceNode, alice, address(0), 0);
    }

    function test_SetRecordLogsOnlyWhatChanges() public {
        vm.startPrank(alice);
        registry.setRecord(aliceNode, alice, resolver, 60);

        vm.recordLogs();
        registry.setRecord(aliceNode, alice, resolver, 60);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].topics[0], INameRegistry.Transfer.selector);
    }

    /// Resolver and TTL survive a transfer, as in ENS: whoever hands a name on
    /// must reset them.
    function test_TransferKeepsResolverAndTTL() public {
        vm.startPrank(alice);
        registry.setRecord(aliceNode, alice, resolver, 60);
        registry.setOwner(aliceNode, bob);
        _assertRecord(aliceNode, bob, resolver, 60);
    }

    // Parent and child

    function test_ParentOwnerTakesASubnodeBack() public {
        vm.prank(rootOwner);
        registry.setSubnodeOwner(atvNode, ALICE_LABEL, bob);
        assertEq(registry.owner(aliceNode), bob);

        vm.prank(alice);
        _expectUnauthorised(aliceNode, alice);
        registry.setResolver(aliceNode, resolver);
    }

    function test_ParentOwnerCannotWriteTheSubnodeDirectly() public {
        vm.startPrank(rootOwner);
        _expectUnauthorised(aliceNode, rootOwner);
        registry.setOwner(aliceNode, rootOwner);
        _expectUnauthorised(aliceNode, rootOwner);
        registry.setResolver(aliceNode, resolver);
    }

    function test_SubnodeOwnerHasNoPowerOverTheParent() public {
        vm.startPrank(alice);
        _expectUnauthorised(atvNode, alice);
        registry.setOwner(atvNode, alice);
        _expectUnauthorised(atvNode, alice);
        registry.setSubnodeOwner(atvNode, keccak256("bob"), alice);
    }

    function test_SubnodesOutliveATransferOfTheParent() public {
        vm.prank(alice);
        bytes32 subnode = registry.setSubnodeOwner(aliceNode, keccak256("sub"), bob);
        vm.prank(alice);
        registry.setOwner(aliceNode, operator);
        assertEq(registry.owner(subnode), bob);
    }

    // Operators

    function test_OperatorManagesEveryNodeOfTheOwner() public {
        vm.prank(alice);
        bytes32 subnode = registry.setSubnodeOwner(aliceNode, keccak256("sub"), alice);

        vm.expectEmit(address(registry));
        emit INameRegistry.ApprovalForAll(alice, operator, true);
        vm.prank(alice);
        registry.setApprovalForAll(operator, true);
        assertTrue(registry.isApprovedForAll(alice, operator));
        assertFalse(registry.isApprovedForAll(operator, alice));

        vm.startPrank(operator);
        registry.setResolver(aliceNode, resolver);
        registry.setTTL(aliceNode, 60);
        registry.setSubnodeOwner(aliceNode, keccak256("other"), bob);
        registry.setRecord(subnode, bob, resolver, 30);
        registry.setOwner(aliceNode, bob);
        vm.stopPrank();

        _assertRecord(aliceNode, bob, resolver, 60);
        _assertRecord(subnode, bob, resolver, 30);
        assertEq(registry.owner(Namehash.namehash("other.alice.atv")), bob);
    }

    function test_OperatorLosesAccessWhenRevoked() public {
        vm.startPrank(alice);
        registry.setApprovalForAll(operator, true);
        vm.expectEmit(address(registry));
        emit INameRegistry.ApprovalForAll(alice, operator, false);
        registry.setApprovalForAll(operator, false);
        vm.stopPrank();

        assertFalse(registry.isApprovedForAll(alice, operator));
        vm.prank(operator);
        _expectUnauthorised(aliceNode, operator);
        registry.setResolver(aliceNode, resolver);
    }

    /// An approval belongs to the owner, not to the node.
    function test_OperatorLosesAccessWhenTheNodeIsTransferred() public {
        vm.startPrank(alice);
        registry.setApprovalForAll(operator, true);
        registry.setOwner(aliceNode, bob);
        vm.stopPrank();

        vm.prank(operator);
        _expectUnauthorised(aliceNode, operator);
        registry.setOwner(aliceNode, operator);
    }

    function test_OperatorCannotApproveOthersForTheOwner() public {
        vm.prank(alice);
        registry.setApprovalForAll(operator, true);
        vm.prank(operator);
        registry.setApprovalForAll(bob, true);
        assertFalse(registry.isApprovedForAll(alice, bob));
    }

    // Unowned nodes

    function test_NodeOwnedByTheRegistryReadsAsUnowned() public {
        vm.prank(alice);
        registry.setOwner(aliceNode, address(registry));
        assertEq(registry.owner(aliceNode), address(0));
        assertTrue(registry.recordExists(aliceNode));
    }

    function test_GivenUpNodeCanOnlyBeReassignedByTheParent() public {
        vm.prank(alice);
        registry.setOwner(aliceNode, address(0));
        assertFalse(registry.recordExists(aliceNode));

        vm.prank(alice);
        _expectUnauthorised(aliceNode, alice);
        registry.setOwner(aliceNode, alice);

        vm.prank(rootOwner);
        registry.setSubnodeOwner(atvNode, ALICE_LABEL, bob);
        assertEq(registry.owner(aliceNode), bob);
    }

    // Authorisation of every write

    function testFuzz_RevertWhen_CallerIsNotAuthorised(address caller, bytes32 node, bytes32 label) public {
        vm.assume(caller != address(0) && caller != rootOwner && caller != alice);

        bytes32[3] memory nodes = [node, atvNode, aliceNode];
        vm.startPrank(caller);
        for (uint256 i; i < nodes.length; ++i) {
            bytes32 target = nodes[i];
            _expectUnauthorised(target, caller);
            registry.setOwner(target, caller);
            _expectUnauthorised(target, caller);
            registry.setSubnodeOwner(target, label, caller);
            _expectUnauthorised(target, caller);
            registry.setResolver(target, caller);
            _expectUnauthorised(target, caller);
            registry.setTTL(target, 1);
            _expectUnauthorised(target, caller);
            registry.setRecord(target, caller, caller, 1);
            _expectUnauthorised(target, caller);
            registry.setSubnodeRecord(target, label, caller, caller, 1);
        }
    }

    function testFuzz_OwnerWritesAnyRecord(bytes32 label, address newOwner, address newResolver, uint64 newTTL) public {
        vm.assume(newOwner != address(registry));
        vm.prank(alice);
        registry.setSubnodeRecord(aliceNode, label, newOwner, newResolver, newTTL);
        _assertRecord(Namehash.namehash(aliceNode, label), newOwner, newResolver, newTTL);
    }

    // Compatibility with ENS: literal values, so that a changed signature fails.

    function test_SelectorsAreThoseOfENS() public pure {
        assertEq(INameRegistry.setRecord.selector, bytes4(0xcf408823));
        assertEq(INameRegistry.setSubnodeRecord.selector, bytes4(0x5ef2c7f0));
        assertEq(INameRegistry.setSubnodeOwner.selector, bytes4(0x06ab5923));
        assertEq(INameRegistry.setResolver.selector, bytes4(0x1896f70a));
        assertEq(INameRegistry.setOwner.selector, bytes4(0x5b0fc9c3));
        assertEq(INameRegistry.setTTL.selector, bytes4(0x14ab9038));
        assertEq(INameRegistry.setApprovalForAll.selector, bytes4(0xa22cb465));
        assertEq(INameRegistry.owner.selector, bytes4(0x02571be3));
        assertEq(INameRegistry.resolver.selector, bytes4(0x0178b8bf));
        assertEq(INameRegistry.ttl.selector, bytes4(0x16a25cbd));
        assertEq(INameRegistry.recordExists.selector, bytes4(0xf79fe538));
        assertEq(INameRegistry.isApprovedForAll.selector, bytes4(0xe985e9c5));
    }

    function test_EventTopicsAreThoseOfENS() public pure {
        assertEq(
            INameRegistry.NewOwner.selector, bytes32(0xce0457fe73731f824cc272376169235128c118b49d344817417c6d108d155e82)
        );
        assertEq(
            INameRegistry.Transfer.selector, bytes32(0xd4735d920b0f87494915f556dd9b54c8f309026070caea5c737245152564d266)
        );
        assertEq(
            INameRegistry.NewResolver.selector,
            bytes32(0x335721b01866dc23fbee8b6b2c7b1e14d6f05c28cd35a2c934239f94095602a0)
        );
        assertEq(
            INameRegistry.NewTTL.selector, bytes32(0x1d4f9bbfc9cab89d66e1a1562f2233ccbf1308cb4f63de2ead5787adddb8fa68)
        );
        assertEq(
            INameRegistry.ApprovalForAll.selector,
            bytes32(0x17307eab39ab6107e8899845ad3d59bd9653f200f220920489ca2b5937696c31)
        );
    }

    function _expectUnauthorised(bytes32 node, address caller) internal {
        vm.expectRevert(abi.encodeWithSelector(NameRegistry.Unauthorised.selector, node, caller));
    }

    function _assertRecord(bytes32 node, address owner_, address resolver_, uint64 ttl_) internal view {
        assertEq(registry.owner(node), owner_, "owner");
        assertEq(registry.resolver(node), resolver_, "resolver");
        assertEq(registry.ttl(node), ttl_, "ttl");
    }
}
