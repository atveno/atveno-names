// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {Multicallable} from "../src/resolvers/Multicallable.sol";
import {PublicResolver} from "../src/resolvers/PublicResolver.sol";
import {ResolverBase} from "../src/resolvers/ResolverBase.sol";
import {AddrResolver} from "../src/resolvers/profiles/AddrResolver.sol";
import {IAddrResolver} from "../src/resolvers/profiles/IAddrResolver.sol";
import {IAddressResolver} from "../src/resolvers/profiles/IAddressResolver.sol";
import {INameResolver} from "../src/resolvers/profiles/INameResolver.sol";
import {ITextResolver} from "../src/resolvers/profiles/ITextResolver.sol";
import {IVersionableResolver} from "../src/resolvers/profiles/IVersionableResolver.sol";
import {Namehash} from "../src/utils/Namehash.sol";
import {Test} from "forge-std/Test.sol";

contract PublicResolverTest is Test {
    uint256 internal constant ETH = 60;
    uint256 internal constant BTC = 0;
    uint256 internal constant DEFAULT_EVM = 0x80000000;
    /// The coin type of the Atveno test network, chain id 20261117 (ENSIP-11).
    uint256 internal constant ATVENO_TESTNET = 0x80000000 | 20_261_117;

    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal operator = makeAddr("operator");
    address internal delegate = makeAddr("delegate");
    address internal controller = makeAddr("controller");
    address internal reverseRegistrar = makeAddr("reverseRegistrar");
    address internal target = makeAddr("target");

    bytes32 internal atvNode = Namehash.namehash("atv");
    bytes32 internal aliceNode = Namehash.namehash("alice.atv");
    bytes32 internal otherNode = Namehash.namehash("other.atv");
    bytes32 internal bobNode = Namehash.namehash("bob.atv");

    NameRegistry internal registry;
    PublicResolver internal resolver;

    /// This contract owns the root and `atv`; alice owns `alice.atv` and
    /// `other.atv`; bob owns `bob.atv`.
    function setUp() public {
        registry = new NameRegistry(address(this));
        resolver = new PublicResolver(registry, controller, reverseRegistrar);
        registry.setSubnodeOwner(bytes32(0), keccak256("atv"), address(this));
        registry.setSubnodeRecord(atvNode, keccak256("alice"), alice, address(resolver), 0);
        registry.setSubnodeRecord(atvNode, keccak256("other"), alice, address(resolver), 0);
        registry.setSubnodeRecord(atvNode, keccak256("bob"), bob, address(resolver), 0);
    }

    function test_Construction() public view {
        assertEq(address(resolver.ens()), address(registry));
        assertEq(resolver.trustedController(), controller);
        assertEq(resolver.trustedReverseRegistrar(), reverseRegistrar);
    }

    // Address records

    function test_SetAddr() public {
        vm.expectEmit(address(resolver));
        emit IAddressResolver.AddressChanged(aliceNode, ETH, abi.encodePacked(target));
        vm.expectEmit(address(resolver));
        emit IAddrResolver.AddrChanged(aliceNode, target);
        vm.prank(alice);
        resolver.setAddr(aliceNode, target);

        assertEq(resolver.addr(aliceNode), target);
        assertEq(resolver.addr(aliceNode, ETH), abi.encodePacked(target));
        assertTrue(resolver.hasAddr(aliceNode, ETH));
        assertEq(resolver.addr(otherNode), address(0));
    }

    function test_SetAddrByCoinTypeSixtyIsTheSameRecord() public {
        vm.expectEmit(address(resolver));
        emit IAddrResolver.AddrChanged(aliceNode, target);
        vm.prank(alice);
        resolver.setAddr(aliceNode, ETH, abi.encodePacked(target));
        assertEq(resolver.addr(aliceNode), target);
    }

    function test_AnotherCoinTypeIsASeparateRecord() public {
        bytes memory script = hex"76a91462e907b15cbf27d5425399ebf6f0fb50ebb88f1888ac";
        vm.expectEmit(address(resolver));
        emit IAddressResolver.AddressChanged(aliceNode, BTC, script);
        vm.prank(alice);
        resolver.setAddr(aliceNode, BTC, script);

        assertEq(resolver.addr(aliceNode, BTC), script);
        assertEq(resolver.addr(aliceNode), address(0));
        assertFalse(resolver.hasAddr(aliceNode, ETH));
    }

    function test_UnsetAddressIsEmpty() public view {
        assertEq(resolver.addr(aliceNode), address(0));
        assertEq(resolver.addr(aliceNode, ETH), "");
        assertEq(resolver.addr(aliceNode, BTC), "");
        assertFalse(resolver.hasAddr(aliceNode, ETH));
    }

    function test_EVMChainsFallBackToTheDefaultAddress() public {
        vm.startPrank(alice);
        resolver.setAddr(aliceNode, DEFAULT_EVM, abi.encodePacked(target));

        assertEq(resolver.addr(aliceNode), target);
        assertEq(resolver.addr(aliceNode, ETH), abi.encodePacked(target));
        assertEq(resolver.addr(aliceNode, ATVENO_TESTNET), abi.encodePacked(target));
        assertEq(resolver.addr(aliceNode, 0xffffffff), abi.encodePacked(target));
        assertEq(resolver.addr(aliceNode, BTC), "");
        assertEq(resolver.addr(aliceNode, 0x7fffffff), "");
        assertEq(resolver.addr(aliceNode, 0x100000000), "");
        assertFalse(resolver.hasAddr(aliceNode, ATVENO_TESTNET));

        resolver.setAddr(aliceNode, ATVENO_TESTNET, abi.encodePacked(bob));
        assertEq(resolver.addr(aliceNode, ATVENO_TESTNET), abi.encodePacked(bob));
        assertEq(resolver.addr(aliceNode), target);
    }

    /// Zero is a record of its own, so it hides the default; empty bytes remove
    /// the record and bring the default back.
    function test_ZeroAddressIsStoredAndEmptyBytesRemove() public {
        vm.startPrank(alice);
        resolver.setAddr(aliceNode, DEFAULT_EVM, abi.encodePacked(target));

        resolver.setAddr(aliceNode, address(0));
        assertTrue(resolver.hasAddr(aliceNode, ETH));
        assertEq(resolver.addr(aliceNode, ETH), new bytes(20));
        assertEq(resolver.addr(aliceNode), address(0));

        vm.expectEmit(address(resolver));
        emit IAddrResolver.AddrChanged(aliceNode, address(0));
        resolver.setAddr(aliceNode, ETH, "");
        assertFalse(resolver.hasAddr(aliceNode, ETH));
        assertEq(resolver.addr(aliceNode), target);
    }

    function testFuzz_RevertWhen_EVMAddressHasTheWrongLength(uint32 chainId, bytes calldata value) public {
        vm.assume(value.length != 0 && value.length != 20);
        bytes memory expected = abi.encodeWithSelector(AddrResolver.InvalidEVMAddress.selector, value);

        vm.startPrank(alice);
        vm.expectRevert(expected);
        resolver.setAddr(aliceNode, ETH, value);
        vm.expectRevert(expected);
        resolver.setAddr(aliceNode, DEFAULT_EVM | chainId, value);
    }

    function testFuzz_OtherCoinTypesTakeAnyBytes(uint256 coinType, bytes calldata value) public {
        vm.assume(coinType != ETH && (coinType < 0x80000000 || coinType > 0xffffffff));
        vm.prank(alice);
        resolver.setAddr(aliceNode, coinType, value);
        assertEq(resolver.addr(aliceNode, coinType), value);
        assertEq(resolver.hasAddr(aliceNode, coinType), value.length != 0);
    }

    // Text and name records

    function test_SetText() public {
        vm.expectEmit(address(resolver));
        emit ITextResolver.TextChanged(aliceNode, "url", "url", "https://example.org");
        vm.startPrank(alice);
        resolver.setText(aliceNode, "url", "https://example.org");

        assertEq(resolver.text(aliceNode, "url"), "https://example.org");
        assertEq(resolver.text(aliceNode, "avatar"), "");
        assertEq(resolver.text(otherNode, "url"), "");

        resolver.setText(aliceNode, "url", "");
        assertEq(resolver.text(aliceNode, "url"), "");
    }

    function testFuzz_TextRoundTrip(string calldata key, string calldata value) public {
        vm.prank(alice);
        resolver.setText(aliceNode, key, value);
        assertEq(resolver.text(aliceNode, key), value);
    }

    function test_SetName() public {
        vm.expectEmit(address(resolver));
        emit INameResolver.NameChanged(aliceNode, unicode"café.atv");
        vm.prank(alice);
        resolver.setName(aliceNode, unicode"café.atv");
        assertEq(resolver.name(aliceNode), unicode"café.atv");
        assertEq(resolver.name(otherNode), "");
    }

    // Versions

    function test_ClearRecordsStartsEmpty() public {
        vm.startPrank(alice);
        _setAll(aliceNode);
        _setAll(otherNode);

        vm.expectEmit(address(resolver));
        emit IVersionableResolver.VersionChanged(aliceNode, 1);
        resolver.clearRecords(aliceNode);

        assertEq(resolver.recordVersions(aliceNode), 1);
        assertEq(resolver.addr(aliceNode), address(0));
        assertFalse(resolver.hasAddr(aliceNode, ETH));
        assertEq(resolver.text(aliceNode, "url"), "");
        assertEq(resolver.name(aliceNode), "");
        _assertAll(otherNode);

        _setAll(aliceNode);
        _assertAll(aliceNode);
    }

    // Who may write

    function testFuzz_RevertWhen_CallerIsNotAuthorised(address caller, bytes32 unowned) public {
        vm.assume(caller != alice && caller != controller && caller != reverseRegistrar && caller != address(0));
        vm.assume(registry.owner(unowned) == address(0));
        vm.startPrank(caller);
        _expectEveryWriteDenied(aliceNode, caller);
        _expectEveryWriteDenied(unowned, caller);
    }

    function test_ParentOwnerMayNotWrite() public {
        _expectEveryWriteDenied(aliceNode, address(this));
    }

    function test_OperatorWritesEveryNodeOfTheOwner() public {
        vm.expectEmit(address(resolver));
        emit PublicResolver.ApprovalForAll(alice, operator, true);
        vm.prank(alice);
        resolver.setApprovalForAll(operator, true);
        assertTrue(resolver.isApprovedForAll(alice, operator));

        vm.startPrank(operator);
        _setAll(aliceNode);
        _setAll(otherNode);
        _assertAll(aliceNode);
        _assertAll(otherNode);
        resolver.clearRecords(aliceNode);
        _expectEveryWriteDenied(bobNode, operator);
        vm.stopPrank();

        vm.expectEmit(address(resolver));
        emit PublicResolver.ApprovalForAll(alice, operator, false);
        vm.prank(alice);
        resolver.setApprovalForAll(operator, false);
        vm.startPrank(operator);
        _expectEveryWriteDenied(aliceNode, operator);
    }

    function test_DelegateWritesOneNode() public {
        vm.expectEmit(address(resolver));
        emit PublicResolver.Approved(alice, aliceNode, delegate, true);
        vm.prank(alice);
        resolver.approve(aliceNode, delegate, true);
        assertTrue(resolver.isApprovedFor(alice, aliceNode, delegate));
        assertFalse(resolver.isApprovedFor(alice, otherNode, delegate));

        vm.startPrank(delegate);
        _setAll(aliceNode);
        _assertAll(aliceNode);
        _expectEveryWriteDenied(otherNode, delegate);
        vm.stopPrank();

        vm.expectEmit(address(resolver));
        emit PublicResolver.Approved(alice, aliceNode, delegate, false);
        vm.prank(alice);
        resolver.approve(aliceNode, delegate, false);
        vm.startPrank(delegate);
        _expectEveryWriteDenied(aliceNode, delegate);
    }

    /// Approving a delegate for a node one does not own has no effect.
    function test_ApprovalByANonOwnerIsWorthless() public {
        vm.startPrank(bob);
        resolver.approve(aliceNode, delegate, true);
        resolver.setApprovalForAll(delegate, true);
        vm.stopPrank();
        vm.startPrank(delegate);
        _expectEveryWriteDenied(aliceNode, delegate);
    }

    function test_ANewOwnerKeepsTheRecordsButNotTheApprovals() public {
        vm.startPrank(alice);
        _setAll(aliceNode);
        resolver.setApprovalForAll(operator, true);
        resolver.approve(aliceNode, delegate, true);
        registry.setOwner(aliceNode, bob);
        _expectEveryWriteDenied(aliceNode, alice);
        vm.stopPrank();

        vm.startPrank(operator);
        _expectEveryWriteDenied(aliceNode, operator);
        vm.stopPrank();
        vm.startPrank(delegate);
        _expectEveryWriteDenied(aliceNode, delegate);
        vm.stopPrank();

        _assertAll(aliceNode);
        vm.prank(bob);
        resolver.clearRecords(aliceNode);
        assertEq(resolver.addr(aliceNode), address(0));
    }

    /// As in ENS: approvals in the registry are separate from those here.
    function test_RegistryOperatorMayNotWrite() public {
        vm.prank(alice);
        registry.setApprovalForAll(operator, true);
        vm.startPrank(operator);
        _expectEveryWriteDenied(aliceNode, operator);
    }

    function test_RevertWhen_ApprovingOneself() public {
        vm.startPrank(alice);
        vm.expectRevert(PublicResolver.SelfApproval.selector);
        resolver.setApprovalForAll(alice, true);
        vm.expectRevert(PublicResolver.SelfApproval.selector);
        resolver.approve(aliceNode, alice, true);
    }

    function test_TrustedContractsWriteEveryNode() public {
        vm.prank(controller);
        resolver.setText(aliceNode, "url", "controller");
        assertEq(resolver.text(aliceNode, "url"), "controller");

        vm.prank(reverseRegistrar);
        resolver.setName(bobNode, "bob.atv");
        assertEq(resolver.name(bobNode), "bob.atv");
    }

    function test_NobodyIsTrustedWhenTheTrustedContractsAreZero() public {
        resolver = new PublicResolver(registry, address(0), address(0));
        vm.startPrank(controller);
        _expectEveryWriteDenied(aliceNode, controller);
        vm.stopPrank();
        vm.prank(alice);
        resolver.setAddr(aliceNode, target);
        assertEq(resolver.addr(aliceNode), target);
    }

    // Multicall

    function test_MulticallWritesAndReads() public {
        bytes[] memory calls = new bytes[](5);
        calls[0] = abi.encodeWithSignature("setAddr(bytes32,address)", aliceNode, target);
        calls[1] = abi.encodeCall(resolver.setText, (aliceNode, "url", "x"));
        calls[2] = abi.encodeCall(resolver.setName, (otherNode, "other.atv"));
        calls[3] = abi.encodeWithSignature("addr(bytes32)", aliceNode);
        calls[4] = abi.encodeCall(resolver.text, (aliceNode, "url"));
        vm.prank(alice);
        bytes[] memory results = resolver.multicall(calls);

        assertEq(results.length, 5);
        assertEq(results[0], "");
        assertEq(abi.decode(results[3], (address)), target);
        assertEq(abi.decode(results[4], (string)), "x");
        assertEq(resolver.addr(aliceNode), target);
        assertEq(resolver.name(otherNode), "other.atv");
    }

    /// Each call is authorised for the original caller; the batch is undone as a
    /// whole, with the reason of the call that failed.
    function test_RevertWhen_OneCallOfAMulticallFails() public {
        bytes[] memory calls = new bytes[](2);
        calls[0] = abi.encodeCall(resolver.setText, (aliceNode, "url", "x"));
        calls[1] = abi.encodeCall(resolver.setText, (bobNode, "url", "x"));
        vm.prank(alice);
        _expectUnauthorised(bobNode, alice);
        resolver.multicall(calls);
        assertEq(resolver.text(aliceNode, "url"), "");
    }

    function test_RevertWhen_MulticallHasAnUnknownFunction() public {
        bytes[] memory calls = new bytes[](1);
        calls[0] = hex"deadbeef";
        vm.expectRevert(bytes(""));
        resolver.multicall(calls);
    }

    function test_MulticallWithNodeCheck() public {
        bytes[] memory calls = new bytes[](2);
        calls[0] = abi.encodeWithSignature("setAddr(bytes32,address)", aliceNode, target);
        calls[1] = abi.encodeCall(resolver.setText, (aliceNode, "url", "x"));
        vm.prank(controller);
        bytes[] memory results = resolver.multicallWithNodeCheck(aliceNode, calls);
        assertEq(results.length, 2);
        assertEq(resolver.addr(aliceNode), target);
        assertEq(resolver.text(aliceNode, "url"), "x");
    }

    /// What the check is for: the trusted controller passes on a user's calls,
    /// and they must not reach another node, not even nested in a multicall.
    function test_RevertWhen_NodeCheckFindsAnotherNode() public {
        bytes[] memory calls = new bytes[](2);
        calls[0] = abi.encodeCall(resolver.setText, (aliceNode, "url", "x"));
        calls[1] = abi.encodeCall(resolver.setText, (bobNode, "url", "x"));
        vm.startPrank(controller);
        _expectMismatch(aliceNode, bobNode);
        resolver.multicallWithNodeCheck(aliceNode, calls);

        bytes[] memory nested = new bytes[](1);
        nested[0] = abi.encodeCall(resolver.multicall, (calls));
        _expectMismatch(aliceNode, bytes32(uint256(0x20)));
        resolver.multicallWithNodeCheck(aliceNode, nested);

        nested[0] = abi.encodeCall(resolver.multicallWithNodeCheck, (aliceNode, calls));
        _expectMismatch(aliceNode, bobNode);
        resolver.multicallWithNodeCheck(aliceNode, nested);
        assertEq(resolver.text(bobNode, "url"), "");
    }

    /// ENS skips the check for a zero node; this resolver does not.
    function test_RevertWhen_NodeCheckIsForTheRootNode() public {
        bytes[] memory calls = new bytes[](1);
        calls[0] = abi.encodeCall(resolver.setText, (aliceNode, "url", "x"));
        vm.prank(controller);
        _expectMismatch(bytes32(0), aliceNode);
        resolver.multicallWithNodeCheck(bytes32(0), calls);
    }

    function test_RevertWhen_NodeCheckGetsATruncatedCall() public {
        bytes[] memory calls = new bytes[](1);
        calls[0] = abi.encodePacked(resolver.setText.selector, bytes31(aliceNode));
        vm.prank(controller);
        vm.expectRevert(bytes(""));
        resolver.multicallWithNodeCheck(aliceNode, calls);
    }

    // Compatibility with ENS: literal values, so that a changed signature fails.

    function test_SupportsTheInterfacesOfENS() public view {
        assertTrue(resolver.supportsInterface(0x01ffc9a7), "ERC-165");
        assertTrue(resolver.supportsInterface(0x3b3b57de), "addr(bytes32)");
        assertTrue(resolver.supportsInterface(0xf1cb7e06), "addr(bytes32,uint256)");
        assertTrue(resolver.supportsInterface(0x32f111d7), "hasAddr");
        assertTrue(resolver.supportsInterface(0x59d1d43c), "text");
        assertTrue(resolver.supportsInterface(0x691f3431), "name");
        assertTrue(resolver.supportsInterface(0xd700ff33), "recordVersions");
        assertTrue(resolver.supportsInterface(0x4fbf0433), "multicall");
    }

    function test_DoesNotClaimWhatIsLeftOut() public view {
        assertFalse(resolver.supportsInterface(0xffffffff), "invalid id");
        assertFalse(resolver.supportsInterface(0x2203ab56), "ABI");
        assertFalse(resolver.supportsInterface(0xbc1c58d1), "contenthash");
        assertFalse(resolver.supportsInterface(0xc8690233), "pubkey");
        assertFalse(resolver.supportsInterface(0x9061b923), "extended resolution");
    }

    function test_SelectorsAreThoseOfENS() public {
        vm.startPrank(alice);
        _call(abi.encodeWithSelector(0xd5fa2b00, aliceNode, target)); // setAddr(bytes32,address)
        _call(abi.encodeWithSelector(0x8b95dd71, aliceNode, BTC, bytes("btc"))); // setAddr(bytes32,uint256,bytes)
        _call(abi.encodeWithSelector(0x10f13a8c, aliceNode, "url", "x")); // setText
        _call(abi.encodeWithSelector(0x77372213, aliceNode, "alice.atv")); // setName
        assertEq(abi.decode(_call(abi.encodeWithSelector(0x3b3b57de, aliceNode)), (address)), target);
        assertEq(abi.decode(_call(abi.encodeWithSelector(0xf1cb7e06, aliceNode, BTC)), (bytes)), "btc");
        assertTrue(abi.decode(_call(abi.encodeWithSelector(0x32f111d7, aliceNode, BTC)), (bool)));
        assertEq(abi.decode(_call(abi.encodeWithSelector(0x59d1d43c, aliceNode, "url")), (string)), "x");
        assertEq(abi.decode(_call(abi.encodeWithSelector(0x691f3431, aliceNode)), (string)), "alice.atv");
        _call(abi.encodeWithSelector(0x3603d758, aliceNode)); // clearRecords
        assertEq(abi.decode(_call(abi.encodeWithSelector(0xd700ff33, aliceNode)), (uint64)), 1);
        _call(abi.encodeWithSelector(0xa22cb465, operator, true)); // setApprovalForAll
        assertTrue(abi.decode(_call(abi.encodeWithSelector(0xe985e9c5, alice, operator)), (bool)));
        _call(abi.encodeWithSelector(0xa4b91a01, aliceNode, delegate, true)); // approve
        assertTrue(abi.decode(_call(abi.encodeWithSelector(0xa9784b3e, alice, aliceNode, delegate)), (bool)));
        _call(abi.encodeWithSelector(0xac9650d8, new bytes[](0))); // multicall
        _call(abi.encodeWithSelector(0xe32954eb, aliceNode, new bytes[](0))); // multicallWithNodeCheck
    }

    function test_EventTopicsAreThoseOfENS() public pure {
        _assertTopic(
            IAddrResolver.AddrChanged.selector, 0x52d7d861f09ab3d26239d492e8968629f95e9e318cf0b73bfddc441522a15fd2
        );
        _assertTopic(
            IAddressResolver.AddressChanged.selector, 0x65412581168e88a1e60c6459d7f44ae83ad0832e670826c05a4e2476b57af752
        );
        _assertTopic(
            ITextResolver.TextChanged.selector, 0x448bc014f1536726cf8d54ff3d6481ed3cbc683c2591ca204274009afa09b1a1
        );
        _assertTopic(
            INameResolver.NameChanged.selector, 0xb7d29e911041e8d9b843369e890bcb72c9388692ba48b65ac54e7214c4c348f7
        );
        _assertTopic(
            IVersionableResolver.VersionChanged.selector,
            0xc6621ccb8f3f5a04bb6502154b2caf6adf5983fe76dfef1cfc9c42e3579db444
        );
        _assertTopic(
            PublicResolver.ApprovalForAll.selector, 0x17307eab39ab6107e8899845ad3d59bd9653f200f220920489ca2b5937696c31
        );
        _assertTopic(
            PublicResolver.Approved.selector, 0xf0ddb3b04746704017f9aa8bd728fcc2c1d11675041205350018915f5e4750a0
        );
    }

    // Together with the registry

    /// What a client does: hash the name, ask the registry for the resolver, ask
    /// the resolver for the address.
    function test_ResolvesANameThroughTheRegistry() public {
        vm.prank(alice);
        resolver.setAddr(aliceNode, target);

        bytes32 node = Namehash.namehash("alice.atv");
        assertEq(IAddrResolver(registry.resolver(node)).addr(node), target);
    }

    function _setAll(bytes32 node) internal {
        resolver.setAddr(node, target);
        resolver.setText(node, "url", "https://example.org");
        resolver.setName(node, "example.atv");
    }

    function _assertAll(bytes32 node) internal view {
        assertEq(resolver.addr(node), target);
        assertEq(resolver.text(node, "url"), "https://example.org");
        assertEq(resolver.name(node), "example.atv");
    }

    /// Tries every function that changes records, as the current caller.
    function _expectEveryWriteDenied(bytes32 node, address caller) internal {
        _expectUnauthorised(node, caller);
        resolver.setAddr(node, caller);
        _expectUnauthorised(node, caller);
        resolver.setAddr(node, BTC, "x");
        _expectUnauthorised(node, caller);
        resolver.setText(node, "url", "x");
        _expectUnauthorised(node, caller);
        resolver.setName(node, "x");
        _expectUnauthorised(node, caller);
        resolver.clearRecords(node);
    }

    function _expectUnauthorised(bytes32 node, address caller) internal {
        vm.expectRevert(abi.encodeWithSelector(ResolverBase.Unauthorised.selector, node, caller));
    }

    function _expectMismatch(bytes32 expected, bytes32 actual) internal {
        vm.expectRevert(abi.encodeWithSelector(Multicallable.NodeMismatch.selector, expected, actual));
    }

    function _call(bytes memory data) internal returns (bytes memory) {
        (bool ok, bytes memory result) = address(resolver).call(data);
        assertTrue(ok, "call failed");
        return result;
    }

    function _assertTopic(bytes32 actual, bytes32 expected) internal pure {
        assertEq(actual, expected);
    }
}
