// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {Multicallable} from "../src/resolvers/Multicallable.sol";
import {PublicResolver} from "../src/resolvers/PublicResolver.sol";
import {ResolverBase} from "../src/resolvers/ResolverBase.sol";
import {IVersionableResolver} from "../src/resolvers/profiles/IVersionableResolver.sol";
import {ControllerFixture} from "./ControllerFixture.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// Revealing a commitment: payment, records and what is left of earlier holders.
contract RegistrationTest is ControllerFixture {
    // Literal from `cast namehash bob.atv`.
    bytes32 internal constant BOB_ATV_NODE = 0xad23858a8940b16a4221b760f7ce4f06ce7e2684a813ef802ce7e6e5e937fd3d;

    /// `alice.atv` with an address and a text record.
    function _withRecords(address to) internal view returns (IRegistrarController.Registration memory registration) {
        registration = _registration(to);
        registration.resolver = address(resolver);
        registration.data = new bytes[](2);
        registration.data[0] = abi.encodeWithSignature("setAddr(bytes32,address)", ALICE_ATV_NODE, to);
        registration.data[1] = abi.encodeCall(resolver.setText, (ALICE_ATV_NODE, "url", "https://example.org"));
    }

    /// Moves to the first second in which `alice` can be registered again.
    function _outliveAlice() internal {
        vm.warp(registrar.nameExpires(ALICE_ID) + GRACE + 1);
    }

    function _setAllPrices(uint256 annual) internal {
        vm.prank(owner);
        prices.setAnnualPrices([annual, annual, annual, annual, annual]);
    }

    // A registration

    function test_Register() public {
        _commit(_registration(alice));
        uint256 expires = START + MIN_AGE + YEAR;

        vm.expectEmit(address(controller));
        emit IRegistrarController.NameRegistered("alice", bytes32(ALICE_ID), alice, 1 ether, 0, expires);
        vm.prank(alice);
        controller.register{value: 1 ether}(_registration(alice));

        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registrar.nameExpires(ALICE_ID), expires);
        assertEq(registrar.labelOf(ALICE_ID), "alice");
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), address(0));
        assertFalse(controller.available("alice"));
        // Nothing but the price stays with the controller.
        assertEq(address(controller).balance, 1 ether);
        assertEq(registrar.balanceOf(address(controller)), 0);
    }

    function test_RegisterWithRecords() public {
        _register(_withRecords(alice), alice);

        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), address(resolver));
        assertEq(resolver.addr(ALICE_ATV_NODE), alice);
        assertEq(resolver.text(ALICE_ATV_NODE, "url"), "https://example.org");
    }

    function test_TheResolverNeedNotTrustTheController() public {
        resolver = new PublicResolver(registry, address(0), address(0));
        _register(_withRecords(alice), alice);
        assertEq(resolver.addr(ALICE_ATV_NODE), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);

        // The controller had its rights for the registration only.
        vm.prank(address(controller));
        vm.expectRevert(abi.encodeWithSelector(ResolverBase.Unauthorised.selector, ALICE_ATV_NODE, address(controller)));
        resolver.clearRecords(ALICE_ATV_NODE);
    }

    function test_AResolverWithoutRecordsCanBeAnyAddress() public {
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = makeAddr("resolver");
        _register(registration, alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), registration.resolver);
    }

    function test_AnotherAccountCanPay() public {
        _commit(_registration(alice));
        vm.expectEmit(address(controller));
        emit IRegistrarController.NameRegistered("alice", bytes32(ALICE_ID), alice, 1 ether, 0, START + MIN_AGE + YEAR);
        vm.prank(bob);
        controller.register{value: 1 ether}(_registration(alice));
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(bob.balance, 999 ether);
        assertEq(alice.balance, 1000 ether);
    }

    /// Such as a contract wallet from before ERC-721.
    function test_AContractThatDoesNotKnowERC721CanOwnAName() public {
        Wallet wallet = new Wallet(controller);
        _register(_registration(address(wallet)), alice);
        assertEq(registrar.ownerOf(ALICE_ID), address(wallet));
        assertEq(registry.owner(ALICE_ATV_NODE), address(wallet));
    }

    /// The topic that indexers of ENS know; a literal from `cast keccak`.
    function test_TheEventHasTheTopicOfENS() public pure {
        assertEq(
            IRegistrarController.NameRegistered.selector,
            0x69e37f151eb98a09618ddaa80c8cfaf1ce5996867c489f45b555b412271ebf27
        );
    }

    // The commitment

    function test_RevertWhen_NothingWasCommitted() public {
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.CommitmentNotFound.selector, commitment));
        controller.register{value: 1 ether}(_registration(alice));
    }

    function testFuzz_RevertWhen_TheCommitmentIsTooNew(uint256 age) public {
        age = bound(age, 0, MIN_AGE - 1);
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        controller.commit(commitment);
        vm.warp(START + age);
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistrarController.CommitmentTooNew.selector, commitment, START + MIN_AGE, START + age
            )
        );
        controller.register{value: 1 ether}(_registration(alice));
    }

    function testFuzz_RevealsBetweenTheTwoAges(uint256 age) public {
        age = bound(age, MIN_AGE, MAX_AGE - 1);
        controller.commit(controller.makeCommitment(_registration(alice)));
        vm.warp(START + age);
        controller.register{value: 1 ether}(_registration(alice));
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    function test_RevealsAtBothEnds() public {
        controller.commit(controller.makeCommitment(_registration("first", alice)));
        controller.commit(controller.makeCommitment(_registration("last-", alice)));
        vm.warp(START + MIN_AGE);
        controller.register{value: 1 ether}(_registration("first", alice));
        vm.warp(START + MAX_AGE - 1);
        controller.register{value: 1 ether}(_registration("last-", alice));
        assertEq(registrar.balanceOf(alice), 2);
    }

    function testFuzz_RevertWhen_TheCommitmentHasExpired(uint256 age) public {
        age = bound(age, MAX_AGE, 100 * YEAR);
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        controller.commit(commitment);
        vm.warp(START + age);
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistrarController.CommitmentTooOld.selector, commitment, START + MAX_AGE, START + age
            )
        );
        controller.register{value: 1 ether}(_registration(alice));

        // Made again, it works.
        _register(_registration(alice), alice);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    function test_RevertWhen_ACommitmentIsUsedTwice() public {
        _register(_registration(alice), alice);
        bytes32 commitment = controller.makeCommitment(_registration(alice));
        assertEq(controller.commitments(commitment), 0);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        controller.register{value: 1 ether}(_registration(alice));

        // Nor does the old reveal work once the name is free again.
        _outliveAlice();
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.CommitmentNotFound.selector, commitment));
        controller.register{value: 1 ether}(_registration(alice));
    }

    // What can be registered

    function test_RevertWhen_TheNameIsTaken() public {
        _register(_registration(alice), alice);
        _commit(_registration(bob));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        controller.register{value: 1 ether}(_registration(bob));

        vm.warp(registrar.nameExpires(ALICE_ID) + GRACE - MIN_AGE);
        _commit(_registration(bob));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        controller.register{value: 1 ether}(_registration(bob));

        skip(1);
        controller.register{value: 1 ether}(_registration(bob));
        assertEq(registrar.ownerOf(ALICE_ID), bob);
    }

    function test_RevertWhen_TheNameIsReserved() public {
        _commit(_registration("abc", alice));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameReserved.selector, "abc"));
        controller.register{value: 100 ether}(_registration("abc", alice));

        // It counts whether the name is reserved now, not at the commitment.
        _commit(_registration(alice));
        _reserve("alice", true);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.NameReserved.selector, "alice"));
        controller.register{value: 1 ether}(_registration(alice));
        _reserve("alice", false);
        controller.register{value: 1 ether}(_registration(alice));
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    /// `makeCommitment` refuses these, but anyone can hash and commit them.
    function test_RevertWhen_AnInvalidRegistrationWasCommitted() public {
        IRegistrarController.Registration memory registration = _registration("Alice", alice);
        controller.commit(keccak256(abi.encode(registration)));
        registration.label = "alice";
        registration.duration = 28 days - 1;
        controller.commit(keccak256(abi.encode(registration)));
        vm.warp(START + MIN_AGE);

        vm.expectRevert(abi.encodeWithSelector(RegistrarController.DurationTooShort.selector, 28 days - 1));
        controller.register{value: 1 ether}(registration);
        registration = _registration("Alice", alice);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.InvalidLabel.selector, "Alice"));
        controller.register{value: 1 ether}(registration);
    }

    function test_RevertWhen_TheRegistrarDismissedTheController() public {
        vm.prank(owner);
        registrar.removeController(address(controller));
        _commit(_registration(alice));
        vm.expectRevert(abi.encodeWithSelector(BaseRegistrar.NotController.selector, address(controller)));
        controller.register{value: 1 ether}(_registration(alice));
    }

    // Payment

    function test_RevertWhen_TooLittleIsSent() public {
        _commit(_registration(alice));
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.InsufficientValue.selector, 1 ether, 1 ether - 1));
        controller.register{value: 1 ether - 1}(_registration(alice));
    }

    function testFuzz_ReturnsWhatWasSentTooMuch(uint256 excess) public {
        excess = bound(excess, 0, 999 ether);
        _commit(_registration(alice));
        vm.prank(bob);
        controller.register{value: 1 ether + excess}(_registration(alice));
        assertEq(bob.balance, 999 ether);
        assertEq(address(controller).balance, 1 ether);
    }

    /// The value sent is the buyer's limit when the price changes meanwhile.
    function test_ThePriceIsThatOfTheReveal() public {
        _commit(_registration(alice));
        _setAllPrices(3 ether);
        vm.startPrank(alice);
        vm.expectRevert(abi.encodeWithSelector(RegistrarController.InsufficientValue.selector, 3 ether, 2 ether));
        controller.register{value: 2 ether}(_registration(alice));
        vm.stopPrank();

        _setAllPrices(0.5 ether);
        vm.prank(alice);
        controller.register{value: 2 ether}(_registration(alice));
        assertEq(alice.balance, 999.5 ether);
    }

    /// {PriceOracle} has no premium, but another oracle may.
    function test_APremiumIsPartOfThePrice() public {
        _mockPrice(1 ether, 0.25 ether);
        _commit(_registration(alice));
        vm.startPrank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(RegistrarController.InsufficientValue.selector, 1.25 ether, 1.25 ether - 1)
        );
        controller.register{value: 1.25 ether - 1}(_registration(alice));

        vm.expectEmit(address(controller));
        emit IRegistrarController.NameRegistered(
            "alice", bytes32(ALICE_ID), alice, 1 ether, 0.25 ether, START + MIN_AGE + YEAR
        );
        controller.register{value: 2 ether}(_registration(alice));
        assertEq(alice.balance, 998.75 ether);
    }

    function test_AFreeNameReturnsEverything() public {
        _setAllPrices(0);
        _commit(_registration(alice));
        vm.prank(alice);
        controller.register{value: 1 ether}(_registration(alice));
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(alice.balance, 1000 ether);
    }

    /// Contract wallets run code when they are paid; 2,300 gas is not enough.
    function test_RefundsAContractWallet() public {
        Wallet wallet = new Wallet(controller);
        vm.deal(address(wallet), 5 ether);
        _commit(_registration(alice));
        wallet.register(_registration(alice), 5 ether);
        assertEq(address(wallet).balance, 4 ether);
        assertEq(wallet.received(), 4 ether);
    }

    function test_AContractThatTakesNoRefundPaysTheExactPrice() public {
        Wallet wallet = new Wallet(controller);
        wallet.refusePayments();
        vm.deal(address(wallet), 5 ether);
        _commit(_registration(alice));
        vm.expectRevert(Wallet.PaymentRefused.selector);
        wallet.register(_registration(alice), 1 ether + 1);

        wallet.register(_registration(alice), 1 ether);
        assertEq(registrar.ownerOf(ALICE_ID), alice);
    }

    function test_RevertWhen_MoneyIsSentWithoutACall() public {
        vm.prank(alice);
        (bool success,) = address(controller).call{value: 1 ether}("");
        assertFalse(success);
    }

    // Records

    /// The resolver trusts the controller with every node, so a buyer must not
    /// reach other names through it.
    function test_RevertWhen_ARecordIsForAnotherName() public {
        IRegistrarController.Registration memory registration = _withRecords(alice);
        registration.data[1] = abi.encodeWithSignature("setAddr(bytes32,address)", BOB_ATV_NODE, alice);
        _commit(registration);
        vm.expectRevert(abi.encodeWithSelector(Multicallable.NodeMismatch.selector, ALICE_ATV_NODE, BOB_ATV_NODE));
        controller.register{value: 1 ether}(registration);
        assertEq(resolver.addr(BOB_ATV_NODE), address(0));
    }

    function test_RevertWhen_ARecordCannotBeSet() public {
        IRegistrarController.Registration memory registration = _withRecords(alice);
        registration.data[1] = abi.encodeWithSignature("unknown(bytes32)", ALICE_ATV_NODE);
        _commit(registration);
        vm.expectRevert();
        controller.register{value: 1 ether}(registration);
        assertTrue(controller.available("alice"));

        // Records need a resolver with code.
        registration = _withRecords(alice);
        registration.resolver = makeAddr("resolver");
        _commit(registration);
        vm.expectRevert();
        controller.register{value: 1 ether}(registration);
        assertTrue(controller.available("alice"));
    }

    // Registering a name again

    /// Everything the last holder can leave behind.
    function _registerForBobWithLeftovers() internal {
        _register(_withRecords(bob), bob);
        vm.startPrank(bob);
        registry.setTTL(ALICE_ATV_NODE, 3600);
        resolver.approve(ALICE_ATV_NODE, makeAddr("delegate"), true);
        vm.stopPrank();
        _outliveAlice();
        // Until someone registers the name, it still points to its last holder.
        assertEq(resolver.addr(ALICE_ATV_NODE), bob);
    }

    function test_ANameRegisteredAgainStartsWithoutTheOldRecords() public {
        _registerForBobWithLeftovers();
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = address(resolver);
        _register(registration, alice);

        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), address(resolver));
        assertEq(registry.ttl(ALICE_ATV_NODE), 0);
        assertEq(resolver.addr(ALICE_ATV_NODE), address(0));
        assertEq(resolver.text(ALICE_ATV_NODE, "url"), "");

        vm.prank(makeAddr("delegate"));
        vm.expectRevert(
            abi.encodeWithSelector(ResolverBase.Unauthorised.selector, ALICE_ATV_NODE, makeAddr("delegate"))
        );
        resolver.clearRecords(ALICE_ATV_NODE);
    }

    function test_ANameRegisteredAgainCanHaveNewRecords() public {
        _registerForBobWithLeftovers();
        IRegistrarController.Registration memory registration = _withRecords(alice);
        registration.data[1] = abi.encodeCall(resolver.setText, (ALICE_ATV_NODE, "email", "alice@example.org"));
        _register(registration, alice);

        assertEq(resolver.addr(ALICE_ATV_NODE), alice);
        assertEq(resolver.text(ALICE_ATV_NODE, "email"), "alice@example.org");
        assertEq(resolver.text(ALICE_ATV_NODE, "url"), "");
    }

    function test_ANameRegisteredAgainWithoutAResolverHasNone() public {
        _registerForBobWithLeftovers();
        _register(_registration(alice), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), address(0));
        assertEq(registry.ttl(ALICE_ATV_NODE), 0);
    }

    function test_ANameRegisteredAgainCanHaveAnyResolver() public {
        _registerForBobWithLeftovers();
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = makeAddr("resolver");
        _register(registration, alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), registration.resolver);
    }

    /// Better no registration than one with the records of someone else.
    function test_RevertWhen_TheOldRecordsCannotBeCleared() public {
        _registerForBobWithLeftovers();
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = address(new StubbornResolver());
        _commit(registration);
        vm.expectRevert(StubbornResolver.NotCleared.selector);
        controller.register{value: 1 ether}(registration);
    }

    /// Clearing costs gas, and a new name has nothing to clear.
    function test_ANewNameIsNotCleared() public {
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = address(new StubbornResolver());
        _register(registration, alice);
        assertEq(registry.resolver(ALICE_ATV_NODE), registration.resolver);
    }

    // Calls back into the controller

    function test_AResolverCannotRegisterTheNameTwice() public {
        ReenteringResolver other = new ReenteringResolver(controller);
        IRegistrarController.Registration memory registration = _registration(alice);
        registration.resolver = address(other);
        registration.data = new bytes[](1);
        registration.data[0] = abi.encode(ALICE_ATV_NODE);
        // A second commitment for the same name, revealed in the middle of the
        // first registration.
        controller.commit(controller.makeCommitment(_registration(address(other))));
        other.revealLater(_registration(address(other)));
        vm.deal(address(other), 1 ether);
        _register(registration, alice);

        assertEq(other.failure(), abi.encodeWithSelector(RegistrarController.NameNotAvailable.selector, "alice"));
        assertEq(registrar.ownerOf(ALICE_ID), alice);
        assertEq(registry.owner(ALICE_ATV_NODE), alice);
        assertEq(address(controller).balance, 1 ether);
    }
}

/// A contract wallet that keeps books of what it receives.
contract Wallet {
    IRegistrarController private immutable _controller;
    uint256 public received;
    bool private _refuses;

    error PaymentRefused();

    constructor(IRegistrarController controller) {
        _controller = controller;
    }

    function refusePayments() external {
        _refuses = true;
    }

    function register(IRegistrarController.Registration calldata registration, uint256 value) external {
        _controller.register{value: value}(registration);
    }

    receive() external payable {
        if (_refuses) revert PaymentRefused();
        received += msg.value;
    }
}

/// Says that it has record versions, but clears nothing.
contract StubbornResolver is IERC165 {
    error NotCleared();

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == type(IERC165).interfaceId || interfaceId == type(IVersionableResolver).interfaceId;
    }

    function clearRecords(bytes32) external pure {
        revert NotCleared();
    }
}

/// Reveals another registration when it should set records.
contract ReenteringResolver {
    IRegistrarController private immutable _controller;
    IRegistrarController.Registration private _registration;
    bytes public failure;

    constructor(IRegistrarController controller) {
        _controller = controller;
    }

    function revealLater(IRegistrarController.Registration calldata registration) external {
        _registration = registration;
    }

    function multicallWithNodeCheck(bytes32, bytes[] calldata) external returns (bytes[] memory results) {
        try _controller.register{value: 1 ether}(_registration) {}
        catch (bytes memory reason) {
            failure = reason;
        }
        return results;
    }
}
