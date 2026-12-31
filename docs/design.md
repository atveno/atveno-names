# Design

How the `.atv` name service is built: what it takes from ENS, what it changes
and drops, which contracts it has, their parameters, and how dependencies are
pinned.

## Base: ENS contracts v1.7.0

| Item | Value |
| --- | --- |
| Repository | <https://github.com/ensdomains/ens-contracts> |
| Release | `v1.7.0` (the newest tag on 2026-12-18) |
| Commit | `9b034936a42f462fc04bc0a929a419ede5e18d59` (2026-03-13) |
| Licence | MIT, "Copyright (c) 2018, True Names Limited" |

ENS is a reference, not a build dependency: a contract that adapts an ENS file
is a copy in `src/`, changed as described below. Every adapted file keeps the
upstream notice and says where it came from, in this form:

```solidity
// SPDX-License-Identifier: MIT
// Adapted from ens-contracts v1.7.0, contracts/registry/ENSRegistry.sol
// (https://github.com/ensdomains/ens-contracts), Copyright (c) 2018, True
// Names Limited, MIT licence. Changes: <one line per change>.
pragma solidity 0.8.24;
```

Function signatures, selectors, events and ERC-165 interface ids stay those of
ENS wherever a function exists in both, so that viem, wallets and explorers
that speak ENS work unchanged. Contract names drop the "ENS" and "ETH"
prefixes, because the top-level name is not `eth`.

ENS v1.7.0 builds its registrar and controller on OpenZeppelin 4.9.3. This
project uses OpenZeppelin 5.4.0 (see [Dependencies](#dependencies)), so
adapted code moves to the 5.x API: `Ownable(initialOwner)`, the `_update` hook
instead of `_beforeTokenTransfer`, custom errors. In particular, ENS makes
expired names untransferable by overriding `ownerOf` and the 2.x
`_isApprovedOrOwner`; with OpenZeppelin 5 the registrar must also block
transfers of expired tokens in `_update`, except for its own mint and burn.

## Contracts

The registry, resolver and reverse registrar keep ENS's architecture. The
registrar, price contract and controller follow ENS's split of roles with the
changes listed.

| Contract | Upstream counterpart | Role |
| --- | --- | --- |
| `NameRegistry` | `registry/ENSRegistry.sol`, `registry/ENS.sol` | Owner, resolver and TTL per node; subnodes; operator approvals |
| `Root` | `root/Root.sol`, `root/Controllable.sol` | Owns the root node; controllers its owner appoints assign top-level names; the owner can lock them |
| `Label` (library) | `utils/StringUtils.sol` (part) | Length of a label in characters; label checks |
| `Namehash` (library) | `utils/NameCoder.sol` (part) | `namehash` and label hashing on-chain; DNS-encoded names follow with `UniversalResolver` |
| `PublicResolver` | `resolvers/PublicResolver.sol` and profiles | Address, text and name records; multicall; ERC-165 |
| `BaseRegistrar` | `ethregistrar/BaseRegistrarImplementation.sol` | Owns the top-level node; ERC-721 with enumeration; expiries; stores each plain label |
| `PriceOracle` | `ethregistrar/StablePriceOracle.sol` | Annual price in ATV wei by label length |
| `ReservedNames` | none | Reserved labels: a length threshold plus an owner-managed list |
| `RegistrarController` | `ethregistrar/ETHRegistrarController.sol` | Commit and reveal, registration, renewal, refunds, withdrawal |
| `ReverseRegistrar` | `reverseRegistrar/ReverseRegistrar.sol` | `addr.reverse` records and primary names |
| `NameRenderer` | none | On-chain token metadata (JSON and SVG); replaceable by the owner |
| `UniversalResolver` | `universalResolver/UniversalResolver.sol` | The resolution entry point viem calls, without off-chain lookups |
| `BulkRenewal` | `ethregistrar/BulkRenewal.sol` | Price and renew several names in one transaction |

Subdomains need no contract of their own: the owner of a name creates
them in `NameRegistry` (`setSubnodeRecord`).

### What changes

- **Top-level name.** A deployment parameter (default `atv`). `BaseRegistrar`
  takes its node, and `RegistrarController` reads it from there; the controller
  needs the label itself only to write primary names.
- **Plain labels on-chain.** The token id stays `uint256(keccak256(label))`,
  as in ENS. The controller passes the label itself to
  `BaseRegistrar.register(string label, address registrant, uint256 duration)`,
  which stores it, so `labelOf(tokenId)` and the ERC-721 enumeration list every
  name without an indexer.
- **ERC-721 enumeration.** `BaseRegistrar` extends `ERC721Enumerable`.
- **Metadata.** `tokenURI` delegates to the `NameRenderer` set in
  `BaseRegistrar`; the owner can replace it (`setRenderer`, with an event).
- **Prices.** ENS prices in USD through a Chainlink oracle. Here the owner
  sets an annual price in ATV wei for each label length (`setAnnualPrices`);
  the price of a registration or renewal is
  `annualPrice(length) * duration / 365 days`, rounded up, so that splitting a
  duration never makes it cheaper. A zero price makes names of that length
  free, for any duration, as there is no maximum. A change applies at once, also
  to transactions that are waiting to be mined. There is no premium for recently
  expired names; the `premium` field of ENS's `Price` struct is kept and is
  always 0.
- **Reserved labels.** Labels of at most `reservedMaxLength` characters
  (default 3) and labels on the owner's list cannot be registered through
  the controller. A label on the list is released by taking it off. A short
  one is released only by lowering the threshold, together with every other
  label of its length; to give out a single one, the owner appoints itself a
  controller of `BaseRegistrar` and registers it there. `ReservedNames`
  refuses to list a label that fails the checks below: `Alice` on the list
  would not protect `alice`. Reserving a label does not touch a registration
  that exists.
- **Label checks on-chain.** The controller accepts a label only if it is
  non-empty, at most 255 bytes (a DNS-encoded label carries its length in one
  byte, and the universal resolver uses DNS encoding), has no ASCII characters
  other than `a` to `z`, `0` to `9`, `-`, `_` and `$` (`Label.isValid`), and
  is not reserved. Those are the only ASCII characters that ENSIP-15 leaves in
  a name, so nobody can buy `alice` followed by a space and pass it off as
  `alice`. ENS leaves this to its clients. Look-alikes outside ASCII, such as a
  no-break space, still pass; only normalisation catches them. Length in
  characters (`Label.length`) counts UTF-8 code points, as ENS's
  `StringUtils.strlen` does; in malformed UTF-8, stray continuation bytes do
  not count, so they cannot make a label look longer and cheaper. Full
  ENSIP-15 normalisation happens in the web app; the on-chain checks only
  reject what can never be a normalised label.
- **Commitments.** Same scheme as ENS (`makeCommitment` hashes the whole
  registration with the secret), with the ages below. The registration
  struct drops `referrer`; a single reverse-record flag comes with
  `ReverseRegistrar`. `makeCommitment` rejects what could never be registered,
  so that nobody waits for nothing: an invalid label, a duration under the
  minimum, records without a resolver, and as owner the zero address, the
  registry, the registrar or the controller, which could not use the name.
  Reserved names and availability can change, so they are checked at the reveal.
  Whoever answers an `eth_call` to `makeCommitment` learns the secret, so
  clients should hash the ABI-encoded registration themselves. A commitment
  works from the minimum age until just before the maximum age, once. From the
  maximum age on it can be made again, but not earlier, or anyone who sees it
  could restart its wait.
- **First records.** The controller registers a name to itself, sets the
  records, and only then hands the node and the token over to the owner. ENS
  hands the node over first, so its resolver has to trust the controller; here
  any resolver that accepts the owner of a node will do, and `PublicResolver`
  gives the controller no rights of its own. Every call must be for the node
  being registered (`multicallWithNodeCheck`). An approval given in one of them
  has no effect, because the controller gives it, not the new owner. The token
  is not sent with `safeTransferFrom`, as in ENS, so a contract that does not
  know ERC-721 can own a name.
- **Names registered again.** In ENS the resolver, or the records in it, can
  survive from the last holder, so that a name still points to their address.
  Here the resolver and TTL are always replaced, also by none, and the records
  of the node are cleared if the new resolver has record versions; if it cannot
  clear them, the registration reverts. Two things are left to the new holder.
  Records in a resolver not chosen at registration are still there, so clear
  them (`clearRecords`) when setting that resolver later. And subdomains of the
  last holder stay until the new one reassigns them, as in ENS.
- **Renewals.** As in ENS, anyone can renew any name, for any duration. Reserved
  names can be renewed too. The controller refuses a renewal in the grace period
  that would end before now, because the name would still be expired.
- **Funds.** The value sent is the most a buyer pays: the call reverts if the
  price is higher when it is mined, and refunds the rest in the same call. ENS
  refunds with 2,300 gas, too little for many contract wallets; here the refund
  forwards all gas, which is safe because it comes last. A contract that cannot
  receive a payment has to send the exact price. `withdraw` sends the
  controller's balance to the treasury, not to the owner.
- **Ownership.** Every contract with an owner uses `Ownable2Step`. The owner
  and the treasury are constructor parameters; the owner can change the
  treasury, with an event. No proxies: a new version is a new deployment.
- **Reverse records.** Only `addr.reverse` (ENSIP-3). The controller may set
  the primary name at registration.
- **Registry and root.** `NameRegistry` takes the first owner of the root node
  as a constructor parameter, so that a factory can deploy it. A deployment
  creates the registry with the deployer as root owner, then `Root`, then
  transfers the root node to `Root`, which can never give it away. As in ENS,
  only controllers of `Root` assign top-level names; its owner appoints them
  and must appoint itself to assign one. Until a top-level name is locked, a
  controller can also reassign it, so dismiss controllers after deployment.
- **Resolver.** `PublicResolver` accepts changes from the owner of a node in
  the registry, from operators and per-node delegates the owner approved in
  the resolver, and from one contract trusted for every node: the reverse
  registrar (primary names). ENS trusts its registrar controller as well; that
  is not needed here (see First records), so a fault in a controller cannot
  reach the records of names it is not registering, and a new controller works
  with the same resolver. As in ENS, approvals given in the registry do not
  count in the resolver, and records survive a change of owner until they are
  cleared (`clearRecords`). The reverse registrar is an immutable constructor
  parameter, so the resolver is deployed after it, and replacing it needs a new
  resolver. Zero trusts nobody. Unlike ENS, `multicallWithNodeCheck` also checks when the
  node is zero, and a failing call in a multicall reverts with its own reason.
- **Registrar.** `BaseRegistrar` keeps ENS's controller functions and events
  (`addController`, `removeController`), its 90-day grace period and its
  `reclaim`. A name expires at its expiry time: from then on `ownerOf`
  reverts, and the token can no longer be transferred, approved or
  reclaimed, though it stays in its holder's wallet, so `balanceOf` and the
  enumeration still count it. A controller can renew it until the
  grace period ends; renewal counts from the old expiry, so a renewal shorter
  than the time since then leaves the name expired, which `RegistrarController`
  does not allow. After the grace period anyone can register it again, which
  burns the old token and mints it to the new registrant; the stored label
  stays. A zero duration reverts, and so does any expiry that would overflow
  once the grace period is added, which would otherwise make the name
  unavailable for good. As in ENS, transferring the token does not change the
  owner in the registry until the holder calls `reclaim`, and the registrar
  checks no label: that is the controller's job. The registrar works only while
  it owns the top-level node, so nothing can be registered until a controller of
  `Root` assigns it. If the node is assigned to another address, registering,
  renewing and reclaiming stop; names already issued keep their holders and
  registry owners.
- **Coin types.** `addr(node)` is the record for coin type 60, as in ENS. It is
  what wallets and viem read by default, so on Atveno it holds the Atveno
  address. Records for other coin types work as in ENS, including the default
  address for EVM chains (`0x80000000`, ENSIP-19).
- **Errors.** Custom errors replace ENS's empty reverts and revert strings.

### What is dropped

| Dropped | Why |
| --- | --- |
| NameWrapper (`wrapper/`) and every NameWrapper path in the resolver and controller | Out of scope |
| DNSSEC (`dnssec-oracle/`, `dnsregistrar/`) | Out of scope |
| Off-chain resolution: CCIP-Read (`ccipRead/`), `OffchainLookup` in the universal resolver, batch gateways | Out of scope |
| `ReverseClaimer` in the resolver | The resolver needs no reverse name of its own |
| ENSIP-19 multichain reverse: `DefaultReverseRegistrar`, `L2ReverseRegistrar`, `StandaloneReverseRegistrar`, signature-based claims | One chain only; `addr.reverse` is enough |
| USD pricing, `StablePriceOracle`'s Chainlink feed, `ExponentialPremiumPriceOracle`, `LinearPremiumPriceOracle` | Prices are in ATV, set by the owner |
| Referrer in registration and events | No referral programme |
| Resolver profiles ABI, content hash, DNS, interface, public key, data (ENSIP-24), extended resolution | Not planned; can be added later without a new registry |
| `ENSRegistryWithFallback`, `MigrationHelper`, `NameMigrated` | Nothing to migrate from |
| `BaseRegistrar.registerOnly` | Only the name wrapper needs a token without a registry record |
| `ERC20Recoverable`, `RegistrarSecurityController`, `RootSecurityController`, `OwnedResolver`, `FIFSRegistrar`, `TestRegistrar`, `StaticBulkRenewal`, `SafeMath` | Not needed |

## Parameters and defaults

Deployment parameters come from a file or the environment; none is
hard-coded for a network.

| Parameter | Contract | Default | Changed by |
| --- | --- | --- | --- |
| Top-level label | `BaseRegistrar`, `RegistrarController` | `atv` | Deployment only |
| Owner | all owned contracts | none, required | Two-step transfer |
| Treasury | `RegistrarController` | none, required | Owner |
| Annual price, 1 to 5+ characters | `PriceOracle` | test network: 1 char 1000 ATV, 2 chars 500, 3 chars 100, 4 chars 10, 5 or more 1 | Owner |
| Reserved length threshold `reservedMaxLength` | `ReservedNames` | 3 characters | Owner |
| Reserved list | `ReservedNames` | empty | Owner |
| Minimum commitment age | `RegistrarController` | 120 s | Deployment only (immutable, as in ENS) |
| Maximum commitment age | `RegistrarController` | 86,400 s (24 h) | Deployment only |
| Minimum registration duration | `RegistrarController` | 28 days (ENS) | Constant |
| Grace period after expiry | `BaseRegistrar` | 90 days (ENS) | Constant |
| Maximum label size | `Label` | 255 bytes | Constant |
| Renderer | `BaseRegistrar` | the `NameRenderer` deployed with it | Owner |
| Confirmations before the web app reports success | web app | 6 | Configuration |

The prices are placeholders for the test network, where ATV has no value.
Production prices are the owner's decision.

### Commitment ages

The commit-then-reveal scheme stops front-running: a reveal publishes the
label and secret, but anyone who copies them needs their own commitment, and
that commitment must be at least the minimum age old before it can be used.
The honest reveal must therefore be mined before an attacker's commitment
matures. ENS on Ethereum uses 60 s, about five 12-second blocks. Atveno
differs in three ways that call for more:

1. **Block interval.** The target is about 10.6 s, but proof-of-work block
   times vary widely: with exponentially distributed intervals, about one block
   in twenty (e^-3) takes more than three times the target, over 30 s.
2. **Timestamps.** A block's timestamp must exceed its parent's, and as on any
   proof-of-work chain a miner has some leeway in choosing it. This design
   allows for up to 30 s of such skew: a miner who mines the reveal of their own
   copied commitment can make it look up to about 30 s older than it is.
3. **Reorganisations.** There is no finality. A reorganisation can put the
   honest reveal back into the mempool, which lengthens the attacker's window.

A minimum of **120 s** is about eleven target blocks; even with 30 s of
timestamp skew an attacker's commitment needs about 90 s, roughly eight and a
half blocks. To win, the attacker must keep the honest reveal out of the
canonical chain for that long, which takes a large share of the hash rate or
a reorganisation about eight blocks deep. The cost to a user is a wait of two
minutes plus the commit's own inclusion, which the web app shows as a
countdown.

A reorganisation that drops the commit makes the reveal fail
(`CommitmentNotFound`, or `CommitmentTooNew` if the commit is re-mined
later). The user loses the reveal's gas but no registration fee, because the
call reverts. To make that rare, the web app sends the reveal only after the
minimum age has passed according to the commit block's timestamp and the
commit has the configured number of confirmations.

The maximum of **24 h** is ENS's default. It lets a user finish a
registration the next day, makes stale commitments expire so the same
commitment can be made again, and keeps state bounded. The controller
requires `maxCommitmentAge > minCommitmentAge`, as ENS does.

Both ages use `block.timestamp`, as in ENS, so that the web app can show a
countdown in seconds. Block numbers would resist timestamp skew better, but
would differ from ENS's interface and make the wait depend on hash rate.

### Chain facts the contracts rely on

- London only: no `PUSH0`, transient storage or `MCOPY`. The compiler target
  and the London guard enforce it (see [README](../README.md#london-only)).
- No randomness from block fields; nothing in this design needs randomness.
- Contract code is limited to 24,576 bytes (EIP-170). London has no limit on
  initcode size (EIP-3860 is not active), but the runtime limit applies.
- Networks: local anvil (chain id 31337, `make anvil`) and the public test
  network (20261117). Every address and chain value is configuration, so that
  another network needs no change to the code.

## Dependencies

Every dependency is pinned to an exact version and commit, from its official
source. `make pins` (part of `make check`, script `tools/check-pins.sh`)
fails if a library's gitlink, its checkout and `foundry.lock` disagree, if the
Foundry image is not pinned by digest, if `solc_version` is not exact, or if a
GitHub Action is not pinned by commit.

| Dependency | Version | Pin | Source |
| --- | --- | --- | --- |
| Foundry image (forge, cast, anvil) | v1.11.0 | `sha256:73cea6c040a2389ba81024b192450226be495638e390d3aa1a943c69b4d94610` (image index) | `ghcr.io/foundry-rs/foundry`, in the `Makefile` |
| solc | 0.8.24+commit.e11b9ed9 | linux-amd64 binary `sha256:fb03a29a517452b9f12bcf459ef37d0a543765bb3bbc911e70a87d6a37c30d5f` | `binaries.soliditylang.org`, installed by forge, which checks the official list; version in `foundry.toml` |
| forge-std | v1.18.0 | `429be6ed31a005436cf769b5919680a53d3cefac` | `github.com/foundry-rs/forge-std`, submodule `lib/forge-std` |
| OpenZeppelin Contracts | v5.4.0 | `c64a1edb67b6e3f4a15cca8909c9482ad33a02b0` | `github.com/OpenZeppelin/openzeppelin-contracts`, submodule `lib/openzeppelin-contracts` |
| ENS contracts (reference only) | v1.7.0 | `9b034936a42f462fc04bc0a929a419ede5e18d59` | `github.com/ensdomains/ens-contracts`, copied and adapted |
| actions/checkout | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` | `github.com/actions/checkout`, in the workflow |

The web app's pins (Node image, npm packages) are added with the web app.

Notes:

- **Why linux/amd64.** solc publishes official Linux builds of 0.8.24 for
  amd64 only. In an arm64 container forge would download a third-party build,
  so the `Makefile` runs the image as `linux/amd64` everywhere (emulated on an
  arm64 host). CI and workstations then use the same compiler binary.
- **Why Foundry v1.11.0.** The `stable` tag of the image still points at
  v1.5.1 (December 2025); v1.11.0 is the newest release tag.
- **Why OpenZeppelin 5.4.0.** From 5.5.0 on, `Strings` imports `Bytes`, which
  uses `mcopy` in inline assembly, so `ERC721`, which imports `Strings`, no
  longer compiles for London. 5.4.0 is the newest release whose `ERC721`,
  `ERC721Enumerable`, `Ownable2Step`, `ReentrancyGuard`, `Base64` and
  `Strings` compile for London; `test/OpenZeppelinLondon.t.sol` keeps it so.
  Never use `ReentrancyGuardTransient`, `TransientSlot`, `Bytes`, `Memory`,
  `Arrays` or other files that need Cancun: they do not compile for London.
- **Submodules.** `make deps` runs `git submodule update --init --depth 1`:
  it fetches only the pinned commit of each library (GitHub serves a commit
  by hash), and not recursively, because OpenZeppelin's own submodules are not
  needed. The `shallow = true` entries in `.gitmodules` keep
  `git clone --recurse-submodules` to a history depth of one as well.

To bump a dependency: check out the new tag in `lib/<name>`, update
`foundry.lock` (tag and commit) and the table above, run `make check`, and
commit the gitlink, the lock and the document together.
