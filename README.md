# atveno-names

The `.atv` name service for Atveno, a proof-of-work EVM chain that runs the
London instruction set. It follows the ENS architecture: a
registry, a registrar that issues each name as an ERC-721 token, resolvers,
reverse records, and a web app to search, register and manage names.

## Quick start

You need Docker, git, make and bash. Nothing else is installed on the host:
Foundry and solc run in a pinned container image.

```bash
git clone <this repository> atveno-names
cd atveno-names
make check
```

`make check` fetches the pinned dependencies (git submodules in `lib/`), then
runs every check of the repository. CI runs the same command
(`.github/workflows/check.yml`).

The local chain from `make anvil` runs anvil with `--hardfork london` in the
background, published on the host's loopback only. Its accounts are anvil's
published development keys: never use them anywhere else.

| Command | What it does |
| --- | --- |
| `make check` | Every check: pins, formatting, build, tests, London guard and its tests |
| `make test` | Solidity tests (`forge test`) |
| `make fmt` | Format the Solidity sources |
| `make build` | Compile into `out/` |
| `make london-guard` | Scan the built bytecode for instructions London lacks |
| `make pins` | Fail if a dependency, the image, solc or an action is not pinned |
| `make deps` | Check out the pinned dependencies |
| `make anvil` | Start a local London chain on `http://127.0.0.1:18545` (chain id 31337) |
| `make anvil-stop` | Stop it (`make anvil-logs` follows its log) |
| `make clean` | Remove build output |
| `make help` | List all targets |

The first run downloads the Foundry image and solc 0.8.24 into `.cache/`. On
an arm64 host the image runs as `linux/amd64` under emulation, because solc
0.8.24 has official Linux builds for amd64 only.

## London only

Atveno runs the London instruction set; opcodes from later EVM versions are
not available. So every contract is compiled with `evm_version = "london"` and
the tests run on a London EVM. The London guard (`tools/london-guard.sh`) is a
second line of defence: it decodes the creation and runtime bytecode of every
artifact and fails on any reachable instruction that London does not define,
such as `PUSH0`, `TLOAD`, `TSTORE`, `MCOPY`, `BLOBHASH` or `BLOBBASEFEE`.
`tools/london-guard-test.sh` proves that it works, including by compiling the
same sample for the compiler's default target, which the guard must reject.
The scanning rules are documented at the top of `tools/london-guard.awk`.

## Layout

| Path | Contents |
| --- | --- |
| `src/` | Contracts |
| `test/` | Foundry tests |
| `tools/` | Repository checks (London guard, pin check) |
| `lib/` | Pinned dependencies (git submodules, recorded in `foundry.lock`) |
| `docs/` | [Design](docs/design.md): ENS base, contracts, parameters, dependencies |
| `.github/workflows/` | CI: `make check` |

`src/ToolchainProbe.sol` only proves the toolchain and is never deployed.

## Licence

MIT, see [LICENSE](LICENSE). Files adapted from
[ens-contracts](https://github.com/ensdomains/ens-contracts) keep their
upstream MIT notice.
