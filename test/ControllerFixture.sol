// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BaseRegistrar} from "../src/registrar/BaseRegistrar.sol";
import {IPriceOracle} from "../src/registrar/IPriceOracle.sol";
import {IRegistrarController} from "../src/registrar/IRegistrarController.sol";
import {PriceOracle} from "../src/registrar/PriceOracle.sol";
import {RegistrarController} from "../src/registrar/RegistrarController.sol";
import {ReservedNames} from "../src/registrar/ReservedNames.sol";
import {NameRegistry} from "../src/registry/NameRegistry.sol";
import {PublicResolver} from "../src/resolvers/PublicResolver.sol";
import {Test} from "forge-std/Test.sol";

/// A controller with everything it needs, and the defaults of docs/design.md.
abstract contract ControllerFixture is Test {
    // Literals from `cast namehash` and `cast keccak`.
    bytes32 internal constant ATV_NODE = 0x6d34e6564dc2d2a58ed711a61b003d4848a663e67e48137a08f60b7c4118d4bc;
    bytes32 internal constant ALICE_ATV_NODE = 0x6195247f05cc707917bee3c5c0c5ae59cf8dbd972f7dd08ae924c294d82407f8;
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
    PublicResolver internal resolver;

    function setUp() public virtual {
        vm.warp(START);
        registry = new NameRegistry(address(this));
        registrar = new BaseRegistrar(registry, ATV_NODE, owner, "Atveno Names", "ATVN");
        registry.setSubnodeOwner(bytes32(0), keccak256("atv"), address(registrar));
        prices = new PriceOracle([uint256(1000 ether), 500 ether, 100 ether, 10 ether, 1 ether], owner);
        reserved = new ReservedNames(3, owner);
        controller = new RegistrarController(registrar, prices, reserved, MIN_AGE, MAX_AGE);
        resolver = new PublicResolver(registry, address(controller), address(0));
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

    /// Makes the oracle answer every question about a price with this one.
    function _mockPrice(uint256 base, uint256 premium) internal {
        vm.mockCall(
            address(prices),
            abi.encodeWithSelector(IPriceOracle.price.selector),
            abi.encode(IPriceOracle.Price({base: base, premium: premium}))
        );
    }

    /// Commits and waits until the commitment can be revealed.
    function _commit(IRegistrarController.Registration memory registration) internal {
        controller.commit(controller.makeCommitment(registration));
        skip(MIN_AGE);
    }

    /// The whole registration, paid by `payer` with the exact price.
    function _register(IRegistrarController.Registration memory registration, address payer) internal {
        _commit(registration);
        uint256 cost = controller.rentPrice(registration.label, registration.duration).base;
        vm.prank(payer);
        controller.register{value: cost}(registration);
    }
}
