// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ControllerFixture} from "./ControllerFixture.sol";

contract RenewalTest is ControllerFixture {
    /// When `alice`, registered in `setUp`, expires.
    uint256 internal expiry;

    function setUp() public override {
        super.setUp();
        _register(_registration(alice), alice);
        expiry = START + MIN_AGE + YEAR;
        assertEq(registrar.nameExpires(ALICE_ID), expiry);
    }

    function test_Renew() public {
        vm.expectEmit(address(controller));
        emit IRegistrarController.NameRenewed("alice", bytes32(ALICE_ID), 2 ether, expiry + 2 * YEAR);
        vm.prank(alice);
        controller.renew{value: 2 ether}("alice", 2 * YEAR);

        assertEq(registrar.nameExpires(ALICE_ID), expiry + 2 * YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(address(controller).balance, 3 ether);
    }

    /// The topic that indexers of ENS know; a literal from `cast keccak`.
    function test_TheEventHasTheTopicOfENS() public pure {
        assertEq(
            IRegistrarController.NameRenewed.selector,
            0x3da24c024582931cfaf8267d8ed24d13a82a8068d5bd337d30ec45cea4e506ae
        );
    }

    function test_AnyoneCanRenewForTheHolder() public {
        vm.prank(bob);
        controller.renew{value: 1 ether}("alice", YEAR);
        assertEq(registrar.nameExpires(ALICE_ID), expiry + YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(bob.balance, 999 ether);
    }

    /// Unlike a registration, a renewal has no minimum.
    function test_AnActiveNameCanBeRenewedByASecond() public {
        vm.prank(bob);
        controller.renew{value: 1 ether}("alice", 1);
        assertEq(registrar.nameExpires(ALICE_ID), expiry + 1);
    }

    // Payment

    function test_RevertWhen_TooLittleIsSent() public {
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.InsufficientValue.selector, 1 ether, 1 ether - 1));
        controller.renew{value: 1 ether - 1}("alice", YEAR);
    }

    function testFuzz_ReturnsWhatWasSentTooMuch(uint256 excess) public {
        excess = bound(excess, 0, 999 ether);
        vm.prank(bob);
        controller.renew{value: 1 ether + excess}("alice", YEAR);
        assertEq(bob.balance, 999 ether);
        assertEq(address(controller).balance, 2 ether);
    }

    /// The renewal costs what `rentPrice` says, all of it.
    function test_APremiumIsPartOfThePrice() public {
        _mockPrice(1 ether, 0.25 ether);
        vm.expectEmit(address(controller));
        emit IRegistrarController.NameRenewed("alice", bytes32(ALICE_ID), 1.25 ether, expiry + YEAR);
        vm.prank(bob);
        controller.renew{value: 2 ether}("alice", YEAR);
        assertEq(bob.balance, 998.75 ether);
    }

    // The grace period

    function test_RenewsUntilTheGracePeriodEnds() public {
        vm.warp(expiry + GRACE);
        controller.renew{value: 1 ether}("alice", YEAR);
        assertEq(registrar.nameExpires(ALICE_ID), expiry + YEAR);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    function test_RevertWhen_TheGracePeriodIsOver() public {
        vm.warp(expiry + GRACE + 1);
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, ALICE_ID));
        controller.renew{value: 1 ether}("alice", YEAR);
    }

    function test_RevertWhen_TheNameWasNeverRegistered() public {
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NameExpired.selector, uint256(keccak256("nobody"))));
        controller.renew{value: 1 ether}("nobody", YEAR);
    }

    /// A renewal counts from the old expiry, so it can end in the past.
    function testFuzz_RevertWhen_TheNameWouldStillBeExpired(uint256 late, uint256 duration) public {
        late = bound(late, 1, GRACE);
        duration = bound(duration, 1, late);
        vm.warp(expiry + late);
        vm.expectRevert(
            abi.encodeWithSelector(RegistrarController.RenewalTooShort.selector, "alice", expiry + duration)
        );
        controller.renew{value: 1 ether}("alice", duration);

        // One second more than the time since the expiry is enough.
        vm.prank(bob);
        controller.renew{value: 1 ether}("alice", late + 1);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    // Names the public cannot register

    function test_AReservedNameCanBeRenewed() public {
        _reserve("alice", true);
        controller.renew{value: 1 ether}("alice", YEAR);
        assertEq(registrar.nameExpires(ALICE_ID), expiry + YEAR);
    }

    /// Short names given out by the owner cost what their length costs.
    function test_AShortNameCanBeRenewed() public {
        vm.prank(owner);
        registrar.register("abc", bob, YEAR);
        uint256 id = uint256(keccak256("abc"));
        uint256 before = registrar.nameExpires(id);
        controller.renew{value: 100 ether}("abc", YEAR);
        assertEq(registrar.nameExpires(id), before + YEAR);
    }
}
