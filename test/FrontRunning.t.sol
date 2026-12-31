// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ControllerFixture} from "./ControllerFixture.sol";

/// Alice registers `alice`. Mallory sees everything that Alice sends before it is
/// mined, and can get other transactions mined first.
contract FrontRunningTest is ControllerFixture {
    address internal mallory = makeAddr("mallory");

    /// When Alice sends the reveal, and Mallory learns the label and the secret.
    uint256 internal constant REVEALED = START + 10 minutes;

    function setUp() public override {
        super.setUp();
        vm.deal(mallory, 1000 ether);
    }

    function _commitAs(address sender, IRegistrarController.Registration memory registration) internal {
        bytes32 commitment = controller.makeCommitment(registration);
        vm.prank(sender);
        controller.commit(commitment);
    }

    function _revealAs(address sender, IRegistrarController.Registration memory registration) internal {
        vm.prank(sender);
        controller.register{value: 1 ether}(registration);
    }

    function _assertAliceHasTheName() internal view {
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
    }

    /// The commitment tells Mallory nothing, and the reveal comes too late: until
    /// Alice's transaction is mined, a commitment made by Mallory is too new.
    function testFuzz_ACopiedRevealComesTooLate(uint256 delay) public {
        delay = bound(delay, 0, MIN_AGE - 1);
        _commitAs(alice, _registration(alice));

        vm.warp(REVEALED);
        IRegistrarController.Registration memory copy = _registration(mallory);
        _commitAs(mallory, copy);

        // Alice's reveal waits for `delay` seconds; Mallory is first in its block.
        vm.warp(REVEALED + delay);
        bytes32 commitment = controller.makeCommitment(copy);
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistrarController.CommitmentTooNew.selector, commitment, REVEALED + MIN_AGE, REVEALED + delay
            )
        );
        _revealAs(mallory, copy);
        _revealAs(alice, _registration(alice));
        _assertAliceHasTheName();

        // Once Mallory's commitment is old enough, the name is taken.
        vm.warp(REVEALED + MIN_AGE);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        _revealAs(mallory, copy);
        _assertAliceHasTheName();
        assertEq(mallory.balance, 1000 ether);
    }

    /// The limit of the scheme, and the reason for the minimum age: it holds only
    /// if a reveal is mined within that time.
    function test_ARevealHeldUpForTheMinimumAgeCanBeBeaten() public {
        _commitAs(alice, _registration(alice));
        vm.warp(REVEALED);
        _commitAs(mallory, _registration(mallory));
        vm.warp(REVEALED + MIN_AGE);
        _revealAs(mallory, _registration(mallory));
        assertEq(registrar.ownerOf(ALICE_ID), mallory);

        // Alice loses the name, but no money.
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        _revealAs(alice, _registration(alice));
        assertEq(alice.balance, 1000 ether);
    }

    /// Sending the very same reveal first only pays for Alice's name.
    function test_AReplayedRevealRegistersTheNameForItsOwner() public {
        _commitAs(alice, _registration(alice));
        vm.warp(REVEALED);
        _revealAs(mallory, _registration(alice));
        _assertAliceHasTheName();
        assertEq(mallory.balance, 999 ether);

        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        _revealAs(alice, _registration(alice));
        assertEq(alice.balance, 1000 ether);
    }

    /// Alice's commitment does not cover a reveal that was changed.
    function test_RevertWhen_ARevealIsAltered() public {
        IRegistrarController.Registration memory original = _registration(alice);
        original.resolver = address(resolver);
        original.data = new bytes[](1);
        original.data[0] = abi.encodeWithSignature("setAddr(bytes32,address)", ALICE_ATV_NODE, alice);
        _commitAs(alice, original);
        vm.warp(REVEALED);

        // Another owner; the same owner, but an address or a resolver of
        // Mallory's; a duration that makes Alice come back sooner.
        IRegistrarController.Registration[4] memory altered;
        for (uint256 i; i < altered.length; ++i) {
            altered[i] = abi.decode(abi.encode(original), (IRegistrarController.Registration));
        }
        altered[0].owner = mallory;
        altered[1].data[0] = abi.encodeWithSignature("setAddr(bytes32,address)", ALICE_ATV_NODE, mallory);
        altered[2].resolver = mallory;
        altered[3].duration = 28 days;
        for (uint256 i; i < altered.length; ++i) {
            bytes32 commitment = controller.makeCommitment(altered[i]);
            vm.expectRevert(abi.encodeWithSelector(RegistrarController.CommitmentNotFound.selector, commitment));
            _revealAs(mallory, altered[i]);
        }

        _revealAs(alice, original);
        _assertAliceHasTheName();
        assertEq(resolver.addr(ALICE_ATV_NODE), alice);
    }

    /// Mallory can copy a commitment without knowing what it says. Alice's own
    /// call then fails, but the commitment is there, and only Alice can reveal it.
    function test_ACopiedCommitmentServesItsAuthor() public {
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        vm.prank(mallory);
        controller.commit(commitment);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.UnexpiredCommitmentExists.selector, commitment));
        controller.commit(commitment);

        // Nor can Mallory restart the wait later on.
        vm.warp(START + MIN_AGE);
        vm.prank(mallory);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.UnexpiredCommitmentExists.selector, commitment));
        controller.commit(commitment);
        _revealAs(alice, _registration(alice));
        _assertAliceHasTheName();
    }

    /// Of two honest buyers, the first to reveal gets the name.
    function test_TwoBuyersOfTheSameName() public {
        _commitAs(bob, _registration(bob));
        vm.warp(START + 1);
        _commitAs(alice, _registration(alice));
        vm.warp(START + 1 + MIN_AGE);
        _revealAs(alice, _registration(alice));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        _revealAs(bob, _registration(bob));
        _assertAliceHasTheName();
        assertEq(bob.balance, 1000 ether);
    }

    /// A reorganisation can drop a commitment, or mine it again later. The reveal
    /// then fails and costs Alice gas, but no fee, and Alice can still go on.
    function test_AReorganisationThatMovesTheCommitment() public {
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        uint256 fork = vm.snapshotState();
        _commitAs(alice, _registration(alice));
        assertEq(controller.commitments(commitment), START);

        // The other branch does not have the commitment yet.
        assertTrue(vm.revertToState(fork));
        vm.warp(START + MIN_AGE);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.CommitmentNotFound.selector, commitment));
        _revealAs(alice, _registration(alice));

        _commitAs(alice, _registration(alice));
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistrarController.CommitmentTooNew.selector, commitment, START + 2 * MIN_AGE, START + MIN_AGE
            )
        );
        _revealAs(alice, _registration(alice));
        assertEq(alice.balance, 1000 ether);

        vm.warp(START + 2 * MIN_AGE);
        _revealAs(alice, _registration(alice));
        _assertAliceHasTheName();
    }
}
