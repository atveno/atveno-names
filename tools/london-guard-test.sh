#!/usr/bin/env bash
# Tests for the London guard. Part of `make check`; runs in the Foundry
# container after `forge build`, which installs the pinned solc.
#
# 1. Hand-made bytecode: every rule in tools/london-guard.awk.
# 2. Artifact mode: a Foundry-style artifact directory.
# 3. Real compiler output. src/ToolchainProbe.sol compiled by solc for its
#    default EVM target (not London) must fail and for London must pass.
#    tools/fixtures/CancunOnly.sol compiled for Cancun must fail with each of
#    TLOAD, TSTORE, MCOPY, BLOBHASH and BLOBBASEFEE, and must not compile for
#    London.
# 4. The whole project built by forge for Shanghai must fail in artifact mode.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
guard=tools/london-guard.sh
solc_version="0.8.24"
solc="${SOLC:-$HOME/.svm/$solc_version/solc-$solc_version}"
probe=src/ToolchainProbe.sol
fixture=tools/fixtures/CancunOnly.sol

failures=0
passes=0

# expect NAME STATUS TEXT COMMAND...: COMMAND must exit with STATUS and, when
# TEXT is not empty, print a line containing TEXT.
expect() {
    local name="$1" want_status="$2" want_text="$3" output status
    shift 3
    set +e
    output="$("$@" 2>&1)"
    status=$?
    set -e
    if [[ "$status" != "$want_status" ]]; then
        printf 'FAIL %s: exit %s, want %s\n%s\n' "$name" "$status" "$want_status" "$output"
        failures=$((failures + 1))
    elif [[ -n "$want_text" && "$output" != *"$want_text"* ]]; then
        printf 'FAIL %s: output lacks "%s"\n%s\n' "$name" "$want_text" "$output"
        failures=$((failures + 1))
    else
        printf 'ok   %s\n' "$name"
        passes=$((passes + 1))
    fi
}

hex() { expect "$1" "$2" "$3" "$guard" --hex t "$4"; }

repeat() { local out="" i; for ((i = 0; i < $2; i++)); do out+="$1"; done; printf '%s' "$out"; }

echo "# hand-made bytecode"
hex "PUSH0 at offset 0"                    1 "t: offset 0x0000: PUSH0 (0x5f)" "5f"
hex "TLOAD"                                1 "TLOAD (0x5c)"       "5c"
hex "TSTORE"                               1 "TSTORE (0x5d)"      "5d"
hex "MCOPY"                                1 "MCOPY (0x5e)"       "5e"
hex "BLOBHASH"                             1 "BLOBHASH (0x49)"    "49"
hex "BLOBBASEFEE"                          1 "BLOBBASEFEE (0x4a)" "4a"
hex "CLZ (Osaka)"                          1 "CLZ (0x1e)"         "1e"
hex "other undefined opcode"               1 "UNDEFINED (0x0c)"   "0c"
hex "0x prefix and upper case"             1 "PUSH0"              "0x5F"
hex "0x5f as PUSH1 data"                   0 "" "605f00"
hex "0x5f inside PUSH32 data"              0 "" "7f$(repeat 5f 32)00"
hex "PUSH data runs past the end"          0 "" "7f5f5f"
hex "after STOP, unreachable"              0 "" "005f"
for op in 56 f3 fd fe ff; do
    hex "after halting 0x$op, unreachable"  0 "" "${op}5f"
done
hex "JUMPI falls through"                  1 "offset 0x0004: PUSH0" "6000575b5f"
hex "JUMPDEST reached by fall-through"     1 "offset 0x0001: PUSH0" "5b5f"
hex "JUMPDEST named by a PUSH"             1 "offset 0x0005: PUSH0" "600456005b5f00"
hex "JUMPDEST named by a PUSH2"            1 "offset 0x0006: PUSH0" "61000556005b5f00"
hex "JUMPDEST nobody jumps to"             0 "" "005b5f"
hex "JUMPDEST named only by dead code"     0 "" "00600556005b5f00"
hex "0x5b inside PUSH data is no JUMPDEST" 0 "" "600456615b5f00"
hex "all findings counted"                 1 "3 post-London" "5f5c5e00"
hex "empty bytecode"                       0 "1 empty" "0x"

# Every opcode London defines, reachable, then each halting opcode on its own.
london_ops=""
for range in "0x01 0x0b" "0x10 0x1d" "0x20 0x20" "0x30 0x48" "0x50 0x55" "0x57 0x5b" "0x80 0xa4" "0xf0 0xf2" "0xf4 0xf5" "0xfa 0xfa"; do
    read -r lo hi <<<"$range"
    for ((op = lo; op <= hi; op++)); do london_ops+="$(printf '%02x' "$op")"; done
done
for ((op = 0x60; op <= 0x7f; op++)); do
    london_ops+="$(printf '%02x' "$op")$(repeat 00 $((op - 0x5f)))"
done
hex "every London opcode is accepted"      0 "" "${london_ops}00"

# A metadata trailer whose IPFS hash is full of 0x5f, behind code that does
# not halt, so that only the metadata rule keeps the hash out of the scan.
cbor="a2646970667358221220$(repeat 5f 32)64736f6c6343000818"
hex "CBOR metadata is not scanned"         0 "" "6001${cbor}0033"
hex "wrong metadata length is scanned"     1 "PUSH0" "6001${cbor}0034"
hex "metadata without solc key is scanned" 1 "PUSH0" "6001${cbor//736f6c63/736f6c64}0033"
hex "library placeholder is PUSH20 data"   0 "" "73__\$0123456789abcdef0123456789abcdef01\$__00"
hex "odd length is rejected"               2 "malformed" "5f0"
hex "non-hex is rejected"                  2 "malformed" "zz"

echo "# artifact directories"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/clean/A.sol" "$tmp/dirty/B.sol" "$tmp/broken/C.sol" "$tmp/clean/build-info" "$tmp/none"
printf '{"abi":[],"bytecode":{"object":"0x6080604052","sourceMap":""},"deployedBytecode":{"object":"0x00","sourceMap":""}}' >"$tmp/clean/A.sol/A.json"
printf '{"not":"an artifact"}' >"$tmp/clean/build-info/x.json"
printf '{"bytecode":{"object":"0x00"},"deployedBytecode":{"object":"0x5f00"}}' >"$tmp/dirty/B.sol/B.json"
printf '{"bytecode":{"object":"0x00"}}' >"$tmp/broken/C.sol/C.json"
expect "clean artifacts pass, build-info skipped" 0 "2 bytecode objects" "$guard" "$tmp/clean"
expect "finding names artifact and field"        1 "B.json#deployedBytecode: offset 0x0000: PUSH0" "$guard" "$tmp/dirty"
expect "several directories"                     1 "4 bytecode objects" "$guard" "$tmp/clean" "$tmp/dirty"
expect "artifact without deployedBytecode"       2 "expected one bytecode and one deployedBytecode" "$guard" "$tmp/broken"
expect "directory without artifacts"             2 "no artifacts found" "$guard" "$tmp/none"
expect "missing directory"                       2 "no such directory" "$guard" "$tmp/missing"

echo "# compiled by solc $solc_version"
if [[ ! -x "$solc" ]]; then
    echo "FAIL solc $solc_version not found at $solc (run forge build first)"
    exit 1
fi
# solc prints "--evm-version version (=shanghai)".
default_target="$("$solc" --help | sed -nE 's/.*--evm-version[^(]*\(=([A-Za-z]+)\).*/\1/p')"
echo "solc default EVM target: $default_target"
if [[ -z "$default_target" || "$default_target" == london ]]; then
    echo "FAIL cannot tell the compiler's default target, or it is London"
    exit 1
fi

# compile SOURCE TARGET: print "<label>\t<hex>" for the creation and the
# runtime code of the contract in SOURCE. An empty TARGET leaves the choice to
# the compiler.
compile() {
    local source="$1" target="$2" args=(--optimize --optimize-runs 200 --bin --bin-runtime)
    [[ -n "$target" ]] && args+=(--evm-version "$target")
    "$solc" "${args[@]}" "$source" 2>"$tmp/solc.err" | awk -v name="$(basename "$source" .sol)" -v target="${target:-default}" '
        /^Binary:$/ { field = "bytecode"; next }
        /^Binary of the runtime part:$/ { field = "deployedBytecode"; next }
        field != "" && /^[0-9a-f]+$/ { printf "%s@%s#%s\t%s\n", name, target, field, $0; field = "" }'
}

# scan SOURCE TARGET FIELD STATUS TEXT...: compile SOURCE for TARGET and scan
# FIELD (bytecode or deployedBytecode); every TEXT must be in the output.
scan() {
    local source="$1" target="$2" field="$3" status="$4" record label text
    shift 4
    record="$(compile "$source" "$target" | grep "#$field"$'\t' || true)"
    label="${record%%$'\t'*}"
    if [[ "$(printf '%s' "$record" | grep -c .)" != 1 ]]; then
        echo "FAIL could not read $field of $source from solc for target ${target:-default}"
        cat "$tmp/solc.err"
        failures=$((failures + 1))
        return
    fi
    for text in "${@:-}"; do
        expect "$label${text:+ reports $text}" "$status" "$text" "$guard" --hex "$label" "${record#*$'\t'}"
    done
}

# The compiler's default target (Shanghai for 0.8.24) emits PUSH0 everywhere.
scan "$probe" "" bytecode         1 "PUSH0 x"
scan "$probe" "" deployedBytecode 1 "PUSH0 x"
scan "$probe" london bytecode         0
scan "$probe" london deployedBytecode 0

# Cancun instructions written in inline assembly reach the runtime code.
scan "$fixture" cancun deployedBytecode 1 "TLOAD x1" "TSTORE x1" "MCOPY x1" "BLOBHASH x1" "BLOBBASEFEE x1"
expect "solc refuses $fixture for London" 1 'Function "tstore" not found' \
    "$solc" --evm-version london --bin "$fixture"

echo "# forge build of the whole project for Shanghai"
if forge build --evm-version shanghai --out "$tmp/out-shanghai" --cache-path "$tmp/cache-shanghai" >"$tmp/forge.log" 2>&1; then
    expect "Shanghai artifacts are rejected" 1 "ToolchainProbe.json#deployedBytecode: offset 0x" "$guard" "$tmp/out-shanghai"
else
    echo "FAIL forge build for Shanghai"
    cat "$tmp/forge.log"
    failures=$((failures + 1))
fi

echo "# $passes passed, $failures failed"
[[ "$failures" == 0 ]]
