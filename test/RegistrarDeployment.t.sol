// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {PriceOracle} from "../src/registrar/PriceOracle.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ReservedNames} from "../src/registrar/ReservedNames.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {PublicResolver} from "../src/resolvers/PublicResolver.sol";
import {Root} from "../src/root/Root.sol";
import {Test} from "forge-std/Test.sol";

/// The registrar behind `Root`, set up in the order a deployment uses.
contract RegistrarDeploymentTest is Test {
    bytes32 internal constant ROOT_NODE = bytes32(0);
    // Literals from `cast namehash` and `cast keccak`.
    bytes32 internal constant ATV_LABEL = 0x44817ff67cf99a8be6ed6e37ef8b15cd1b6646a84f425b57fd4b1267dcfc24ba;
    bytes32 internal constant ATV_NODE = 0x6d34e6564dc2d2a58ed711a61b003d4848a663e67e48137a08f60b7c4118d4bc;
    bytes32 internal constant ALICE_ATV_NODE = 0x6195247f05cc707917bee3c5c0c5ae59cf8dbd972f7dd08ae924c294d82407f8;
    uint256 internal constant ALICE_ID = uint256(0x9c0257114eb9399a2985f8e75dad7600c5d89fe3824ffa99ec1c3eb8bf3b0501);
    uint256 internal constant YEAR = 365 days;

    address internal deployer = makeAddr("deployer");
    address internal owner = makeAddr("owner");
    address internal controller = makeAddr("controller");
    address internal alice = makeAddr("alice");

    NameRegistry internal registry;
    Root internal root;
    BaseRegistrar internal registrar;

    /// Everything up to, but not including, the assignment of `atv`.
    function setUp() public {
        // forge starts at time 1, where a name with expiry zero still looks as if
        // it were in its grace period.
        vm.warp(1_700_000_000);
        vm.startPrank(deployer);
        registry = new NameRegistry(deployer);
        root = new Root(registry, owner);
        registry.setOwner(ROOT_NODE, address(root));
        registrar = new BaseRegistrar(registry, ATV_NODE, owner, "Atveno Names", "ATVN");
        vm.stopPrank();

        vm.prank(owner);
        registrar.addController(controller);
    }

    /// The owner appoints itself for the assignment only.
    function _assignTopLevelName(address to) internal {
        vm.startPrank(owner);
        root.setController(owner, true);
        root.setSubnodeOwner(ATV_LABEL, to);
        root.setController(owner, false);
        vm.stopPrank();
    }

    function _registerAlice() internal {
        vm.prank(controller);
        registrar.register("alice", alice, YEAR);
    }

    function test_RegistersOnceRootAssignsTheTopLevelName() public {
        vm.prank(controller);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        registrar.register("alice", alice, YEAR);

        _assignTopLevelName(address(registrar));
        assertEq(registry.owner(ATV_NODE), address(registrar));
        _registerAlice();
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
    }

    function test_RegisteredNameResolves() public {
        _assignTopLevelName(address(registrar));
        PublicResolver resolver = new PublicResolver(registry, address(0), address(0));
        _registerAlice();

        vm.startPrank(alice);
        registry.setResolver(ALICE_ATV_NODE, address(resolver));
        resolver.setAddr(ALICE_ATV_NODE, alice);
        vm.stopPrank();

        assertEq(PublicResolver(registry.resolver(ALICE_ATV_NODE)).addr(ALICE_ATV_NODE), alice);
    }

    /// With the public controller in place of the one in `setUp`.
    function test_ThePublicRegistersANameThatResolves() public {
        PriceOracle prices = new PriceOracle([uint256(1000 ether), 500 ether, 100 ether, 10 ether, 1 ether], owner);
        RegistrarController publicController =
            new RegistrarController(registrar, prices, new ReservedNames(3, owner), 120, 1 days);
        PublicResolver resolver = new PublicResolver(registry, address(publicController), address(0));
        vm.startPrank(owner);
        registrar.removeController(controller);
        registrar.addController(address(publicController));
        vm.stopPrank();
        _assignTopLevelName(address(registrar));

        IRegistrarController.Registration memory registration = IRegistrarController.Registration({
            label: "alice",
            owner: alice,
            duration: YEAR,
            secret: keccak256("secret"),
            resolver: address(resolver),
            data: new bytes[](1)
        });
        registration.data[0] = abi.encodeWithSignature("setAddr(bytes32,address)", ALICE_ATV_NODE, alice);
        vm.startPrank(alice);
        publicController.commit(publicController.makeCommitment(registration));
        skip(120);
        vm.deal(alice, 2 ether);
        publicController.register{value: 1 ether}(registration);
        publicController.renew{value: 1 ether}("alice", YEAR);
        vm.stopPrank();

        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registrar.nameExpires(ALICE_ID), 1_700_000_120 + 2 * YEAR);
        assertEq(PublicResolver(registry.resolver(ALICE_ATV_NODE)).addr(ALICE_ATV_NODE), alice);
    }

    function test_ReassigningTheTopLevelNameStopsTheRegistrar() public {
        _assignTopLevelName(address(registrar));
        _registerAlice();
        _assignTopLevelName(owner);

        vm.startPrank(controller);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        registrar.register("bob", alice, YEAR);
        vm.expectRevert(BaseRegistrar.RegistrarNotLive.selector);
        registrar.renew(ALICE_ID, YEAR);
        vm.stopPrank();
        // Names already issued stay with their holders.
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
    }

    function test_LockedTopLevelNameStaysWithTheRegistrar() public {
        _assignTopLevelName(address(registrar));
        vm.startPrank(owner);
        root.lock(ATV_LABEL);
        root.setController(owner, true);
        vm.expectRevert(abi.encodeWithSelector(Root.TopLevelNameLocked.selector, ATV_LABEL));
        root.setSubnodeOwner(ATV_LABEL, owner);
        vm.stopPrank();

        _registerAlice();
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }
}
