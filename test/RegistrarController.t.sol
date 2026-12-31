// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IPriceOracle} from "../src/registrar/IPriceOracle.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {PriceOracle} from "../src/registrar/PriceOracle.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ReservedNames} from "../src/registrar/ReservedNames.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {Test} from "forge-std/Test.sol";

contract RegistrarControllerTest is Test {
    // Literals from `cast namehash` and `cast keccak`.
    bytes32 internal constant ATV_NODE = 0x6d34e6564dc2d2a58ed711a61b003d4848a663e67e48137a08f60b7c4118d4bc;
    uint256 internal constant ALICE_ID = uint256(0x9c0257114eb9399a2985f8e75dad7600c5d89fe3824ffa99ec1c3eb8bf3b0501);

    uint256 internal constant GRACE = 90 days;
    uint256 internal constant YEAR = 365 days;
    uint256 internal constant START = 1_700_000_000;
    uint256 internal constant MIN_AGE = 120;
    uint256 internal constant MAX_AGE = 1 days;
    bytes32 internal constant SECRET = keccak256("secret");

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    NameRegistry internal registry;
    BaseRegistrar internal registrar;
    PriceOracle internal prices;
    ReservedNames internal reserved;
    RegistrarController internal controller;

    function setUp() public {
        vm.warp(START);
        registry = new NameRegistry(address(this));
        registrar = new BaseRegistrar(registry, ATV_NODE, owner, "Atveno Names", "ATVN");
        registry.setSubnodeOwner(bytes32(0), keccak256("atv"), address(registrar));
        prices = new PriceOracle([uint256(1000 ether), 500 ether, 100 ether, 10 ether, 1 ether], owner);
        reserved = new ReservedNames(3, owner);
        controller = new RegistrarController(registrar, prices, reserved, MIN_AGE, MAX_AGE);
        vm.startPrank(owner);
        registrar.addController(address(controller));
        // Registers names without the public controller.
        registrar.addController(owner);
        vm.stopPrank();
        vm.deal(alice, 1000 ether);
        vm.deal(bob, 1000 ether);
    }

    /// One year of `alice` for `to`, without a resolver.
    function _registration(address to) internal pure returns (IRegistrarController.Registration memory) {
        return _registration("alice", to);
    }

    function _registration(string memory label, address to)
        internal
        pure
        returns (IRegistrarController.Registration memory)
    {
        return IRegistrarController.Registration({
            label: label, owner: to, duration: YEAR, secret: SECRET, resolver: address(0), data: new bytes[](0)
        });
    }

    function _reserve(string memory label, bool isReserved) internal {
        string[] memory labels = new string[](1);
        labels[0] = label;
        vm.prank(owner);
        reserved.setReserved(labels, isReserved);
    }

    // Construction

    function test_Construction() public view {
        assertEq(address(controller.ens()), address(registry));
        assertEq(address(controller.registrar()), address(registrar));
        assertEq(address(controller.prices()), address(prices));
        assertEq(address(controller.reservedNames()), address(reserved));
        assertEq(controller.minCommitmentAge(), MIN_AGE);
        assertEq(controller.maxCommitmentAge(), MAX_AGE);
        assertEq(controller.MIN_REGISTRATION_DURATION(), 28 days);
    }

    function test_RevertWhen_MaxCommitmentAgeIsNotAboveTheMinimum() public {
        vm.expectRevert(RegistrarController.MaxCommitmentAgeTooLow.selector);
        new RegistrarController(registrar, prices, reserved, 60, 59);
        vm.expectRevert(RegistrarController.MaxCommitmentAgeTooLow.selector);
        new RegistrarController(registrar, prices, reserved, 60, 60);
        assertEq(new RegistrarController(registrar, prices, reserved, 60, 61).maxCommitmentAge(), 61);
    }

    function test_RevertWhen_MaxCommitmentAgeReachesBeyond1970() public {
        vm.expectRevert(RegistrarController.MaxCommitmentAgeTooHigh.selector);
        new RegistrarController(registrar, prices, reserved, MIN_AGE, START + 1);

        // At the limit, a commitment never made does not look unexpired.
        RegistrarController other = new RegistrarController(registrar, prices, reserved, MIN_AGE, START);
        other.commit(SECRET);
        assertEq(other.commitments(SECRET), START);
    }

    // Availability and price

    function test_Valid() public view {
        assertTrue(controller.valid("alice"));
        assertTrue(controller.valid(unicode"café"));
        // Reserved, but well formed.
        assertTrue(controller.valid("abc"));
        assertFalse(controller.valid(""));
        assertFalse(controller.valid("Alice"));
        assertFalse(controller.valid("alice.atv"));
    }

    function test_AvailableOnlyIfValidOpenAndFree() public {
        assertTrue(controller.available("alice"));
        assertTrue(controller.available(unicode"café"));

        assertFalse(controller.available(""));
        assertFalse(controller.available("Alice"));
        assertFalse(controller.available("abc")); // reserved by length

        _reserve("alice", true);
        assertFalse(controller.available("alice"));
        _reserve("alice", false);
        assertTrue(controller.available("alice"));

        vm.prank(owner);
        registrar.register("alice", alice, YEAR);
        assertFalse(controller.available("alice"));
        vm.warp(START + YEAR + GRACE);
        assertFalse(controller.available("alice"));
        vm.warp(START + YEAR + GRACE + 1);
        assertTrue(controller.available("alice"));
    }

    function test_RentPriceIsThatOfTheOracle() public {
        assertEq(controller.rentPrice("alice", YEAR).base, 1 ether);
        assertEq(controller.rentPrice("abcd", 2 * YEAR).base, 20 ether);

        // A new registration has expiry zero; a renewal passes the current one.
        vm.expectCall(address(prices), abi.encodeCall(IPriceOracle.price, ("alice", 0, YEAR)));
        controller.rentPrice("alice", YEAR);
        vm.prank(owner);
        registrar.register("alice", alice, YEAR);
        vm.expectCall(address(prices), abi.encodeCall(IPriceOracle.price, ("alice", START + YEAR, YEAR)));
        controller.rentPrice("alice", YEAR);
    }

    // Making a commitment

    /// Literals from `cast abi-encode` and `cast keccak`, so that clients can
    /// hash a registration without calling the contract.
    function test_CommitmentIsTheHashOfTheEncodedRegistration() public view {
        IRegistrarController.Registration memory registration = IRegistrarController.Registration({
            label: "alice",
            owner: address(0xa11c),
            duration: YEAR,
            secret: 0x5ec7e70000000000000000000000000000000000000000000000000000000000,
            resolver: address(0),
            data: new bytes[](0)
        });
        assertEq(
            controller.makeCommitment(registration), 0xa92f257dd306d94e6d6ef4df8327d54ede6079f83354e5628788c8df6ba56733
        );

        registration.resolver = address(0x5e50);
        registration.data = new bytes[](2);
        registration.data[0] = hex"1234";
        assertEq(
            controller.makeCommitment(registration), 0x721c44f24a68e7a83b3c13b71d6301c3fb3c9db603e660e965cda56d934610df
        );
    }

    function test_CommitmentCoversEveryField() public {
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = makeAddr("resolver");
        registration.data = new bytes[](1);
        registration.data[0] = hex"1234";

        bytes32[] memory seen = new bytes32[](7);
        seen[0] = controller.makeCommitment(registration);
        registration.label = "alicf";
        seen[1] = controller.makeCommitment(registration);
        registration.owner = bob;
        seen[2] = controller.makeCommitment(registration);
        registration.duration += 1;
        seen[3] = controller.makeCommitment(registration);
        registration.secret = bytes32(uint256(registration.secret) + 1);
        seen[4] = controller.makeCommitment(registration);
        registration.resolver = bob;
        seen[5] = controller.makeCommitment(registration);
        registration.data[0] = hex"1235";
        seen[6] = controller.makeCommitment(registration);

        for (uint256 i; i < seen.length; ++i) {
            for (uint256 j = i + 1; j < seen.length; ++j) {
                assertTrue(seen[i] != seen[j]);
            }
        }
    }

    function test_RevertWhen_CommittingToAnInvalidLabel() public {
        string[4] memory labels = ["", "Alice", "alice.atv", "alice "];
        for (uint256 i; i < labels.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(RegistrarController.InvalidLabel.selector, labels[i]));
            controller.makeCommitment(_registration(labels[i], alice));
        }
    }

    function test_RevertWhen_TheOwnerCannotUseTheName() public {
        address[4] memory owners = [address(0), address(registry), address(registrar), address(controller)];
        for (uint256 i; i < owners.length; ++i) {
            vm.expectRevert(abi.encodeWithSelector(RegistrarController.InvalidOwner.selector, owners[i]));
            controller.makeCommitment(_registration(owners[i]));
        }
    }

    function test_RevertWhen_DurationIsTooShort() public {
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.duration = 28 days - 1;
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.DurationTooShort.selector, 28 days - 1));
        controller.makeCommitment(registration);

        registration.duration = 28 days;
        controller.makeCommitment(registration);
    }

    function test_RevertWhen_RecordsHaveNoResolver() public {
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.data = new bytes[](1);
        vm.expectRevert(RegistrarController.ResolverRequiredWhenDataSupplied.selector);
        controller.makeCommitment(registration);

        registration.resolver = makeAddr("resolver");
        controller.makeCommitment(registration);
    }

    // Committing

    function test_CommitRecordsTheTime() public {
        assertEq(controller.commitments(SECRET), 0);
        controller.commit(SECRET);
        assertEq(controller.commitments(SECRET), START);
    }

    /// Whoever sees a commitment cannot restart its wait by making it again.
    function testFuzz_RevertWhen_AnUnexpiredCommitmentIsMadeAgain(address caller, uint256 age) public {
        age = bound(age, 0, MAX_AGE - 1);
        controller.commit(SECRET);
        vm.warp(START + age);
        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.UnexpiredCommitmentExists.selector, SECRET));
        controller.commit(SECRET);
        assertEq(controller.commitments(SECRET), START);
    }

    function test_AnExpiredCommitmentCanBeMadeAgain() public {
        controller.commit(SECRET);
        vm.warp(START + MAX_AGE);
        controller.commit(SECRET);
        assertEq(controller.commitments(SECRET), START + MAX_AGE);
    }
}
