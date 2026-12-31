// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPriceOracle} from "../src/registrar/IPriceOracle.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ControllerFixture} from "./ControllerFixture.sol";

contract RegistrarControllerTest is ControllerFixture {
    // Construction

    function test_Construction() public view {
        assertEq(address(controller.ens()), address(registry));
        assertEq(controller.baseNode(), ATV_NODE);
        assertEq(address(controller.registrar()), address(registrar));
        assertEq(address(controller.prices()), address(prices));
        assertEq(address(controller.reservedNames()), address(reserved));
        assertEq(controller.minCommitmentAge(), MIN_AGE);
        assertEq(controller.maxCommitmentAge(), MAX_AGE);
        assertEq(controller.MIN_REGISTRATION_DURATION(), 28 days);
    }

    /// Literals from `cast sig`. The functions that take a registration differ
    /// from ENS, whose struct has other fields.
    function test_SelectorsAndInterfaces() public view {
        assertEq(IRegistrarController.rentPrice.selector, bytes4(0x83e7f6ff));
        assertEq(IRegistrarController.available.selector, bytes4(0xaeb8ce9b));
        assertEq(IRegistrarController.commit.selector, bytes4(0xf14fcbc8));
        assertEq(IRegistrarController.renew.selector, bytes4(0xacf1a841));
        assertEq(controller.valid.selector, bytes4(0x9791c097));
        assertEq(IRegistrarController.makeCommitment.selector, bytes4(0x053eaa6e));
        assertEq(IRegistrarController.register.selector, bytes4(0x9858da1e));

        // The exclusive or of the six selectors of IRegistrarController.
        assertTrue(controller.supportsInterface(0xed872b9d));
        assertTrue(controller.supportsInterface(0x01ffc9a7)); // ERC-165
        assertFalse(controller.supportsInterface(0xffffffff));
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
