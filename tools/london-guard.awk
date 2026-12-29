# London guard: report every reachable instruction that the London EVM does
# not define. Called by tools/london-guard.sh; POSIX awk (runs under mawk).
#
# Input: one record per line, "<label>\t<hex bytecode>", "0x" optional.
# Output: one line per finding, then a summary line.
# Exit status: 0 clean, 1 findings, 2 malformed input.
#
# How a bytecode object is scanned:
#
# 1. Library link placeholders ("__$<34 hex>$__") become zero bytes. They only
#    occur inside PUSH20 data.
# 2. The trailing CBOR metadata that solc appends (a map whose length is in the
#    last two bytes and that has a "solc" key) is removed: it is data, and its
#    IPFS hash would otherwise decode as random opcodes.
# 3. The remaining bytes are decoded from offset 0 the way the EVM's
#    jump-destination analysis does it: PUSH1..PUSH32 data is skipped.
# 4. Bytes after a halting instruction (STOP, JUMP, RETURN, REVERT, INVALID,
#    SELFDESTRUCT) cannot run until the next JUMPDEST that some reachable PUSH
#    names as its target. This keeps appended data (the runtime code inside
#    creation code, long string literals) out of the scan. Solc always pushes
#    jump targets as PUSH constants, so no instruction that can run is skipped.
#    The targets are found by iterating to a fixed point.
# 5. Every reachable instruction outside the London instruction set is
#    reported. This covers PUSH0, TLOAD, TSTORE, MCOPY, BLOBHASH and
#    BLOBBASEFEE, and any opcode a later fork adds.

BEGIN {
    FS = "\t"
    for (i = 0; i < 256; i++) HEXBYTE[sprintf("%02x", i)] = i

    # The London instruction set (Berlin plus BASEFEE), in decimal.
    defineRange(0, 11)      # STOP .. SIGNEXTEND
    defineRange(16, 29)     # LT .. SAR
    defineRange(32, 32)     # SHA3
    defineRange(48, 72)     # ADDRESS .. BASEFEE
    defineRange(80, 91)     # POP .. JUMPDEST
    defineRange(96, 127)    # PUSH1 .. PUSH32
    defineRange(128, 164)   # DUP1 .. SWAP16, LOG0 .. LOG4
    defineRange(240, 245)   # CREATE .. CREATE2
    defineRange(250, 250)   # STATICCALL
    defineRange(253, 255)   # REVERT, INVALID, SELFDESTRUCT

    NAME[30] = "CLZ"
    NAME[73] = "BLOBHASH"
    NAME[74] = "BLOBBASEFEE"
    NAME[92] = "TLOAD"
    NAME[93] = "TSTORE"
    NAME[94] = "MCOPY"
    NAME[95] = "PUSH0"
    ORDERED = split("PUSH0 TLOAD TSTORE MCOPY BLOBHASH BLOBBASEFEE CLZ UNDEFINED", ORDER, " ")

    HALT[0] = 1     # STOP
    HALT[86] = 1    # JUMP
    HALT[243] = 1   # RETURN
    HALT[253] = 1   # REVERT
    HALT[254] = 1   # INVALID
    HALT[255] = 1   # SELFDESTRUCT

    JUMPDEST = 91
    MAX_SHOWN = 5   # findings printed per bytecode object

    objects = 0; empty = 0; findings = 0; bad = 0
}

function defineRange(lo, hi,    op) {
    for (op = lo; op <= hi; op++) LONDON[op] = 1
}

function opName(op) {
    return (op in NAME) ? NAME[op] : "UNDEFINED"
}

# Value of the PUSH data at [start, start + size), or -1 when it is not below
# limit. Bytes past the end read as zero, as in the EVM.
function pushValue(start, size, limit,    j, v) {
    v = 0
    for (j = start; j < start + size; j++) {
        v = v * 256 + ((j < n) ? b[j] : 0)
        if (v >= limit) return -1
    }
    return v
}

# Length of the code once a valid trailing CBOR metadata map is removed.
function codeLength(    len, start, j) {
    if (n < 2) return n
    len = b[n - 2] * 256 + b[n - 1]
    start = n - 2 - len
    if (len < 6 || start < 0) return n
    if (b[start] < 160 || b[start] > 191) return n   # CBOR major type 5: map
    for (j = start; j + 4 < n - 2; j++)              # text "solc", 0x64 header
        if (b[j] == 100 && b[j + 1] == 115 && b[j + 2] == 111 && b[j + 3] == 108 && b[j + 4] == 99)
            return start
    return n
}

# One pass over the code. With report = 0 it adds the values of reachable PUSH
# instructions to TARGET and returns how many were new; with report = 1 it
# prints reachable instructions outside the London set and returns their count.
function sweep(label, codeLen, report,    i, op, size, v, reach, found, tally, name, names, sep) {
    reach = 1; found = 0
    split("", tally)
    for (i = 0; i < codeLen; i++) {
        op = b[i]
        if (op == JUMPDEST && (i in TARGET)) reach = 1
        if (op >= 96 && op <= 127) {
            # PUSH data is skipped whether or not it is reachable, so that the
            # decoding stays aligned with the EVM's own.
            size = op - 95
            if (reach && !report) {
                v = pushValue(i + 1, size, codeLen)
                if (v >= 0 && !(v in TARGET)) { TARGET[v] = 1; found++ }
            }
            i += size
            continue
        }
        if (!reach) continue
        if (report && !(op in LONDON)) {
            found++
            tally[opName(op)]++
            if (found <= MAX_SHOWN)
                printf "%s: offset 0x%04x: %s (0x%02x)\n", label, i, opName(op), op
        }
        if (op in HALT) reach = 0
    }
    if (report && found > 0) {
        # Totals per instruction, in a fixed order so that output is stable.
        names = ""; sep = ""
        for (i = 1; i <= ORDERED; i++) {
            name = ORDER[i]
            if (name in tally) { names = names sep name " x" tally[name]; sep = ", " }
        }
        printf "%s: %d in total: %s\n", label, found, names
    }
    return found
}

{
    label = $1
    hex = tolower($2)
    sub(/^0x/, "", hex)
    while (match(hex, /__\$[0-9a-f]+\$__/))
        hex = substr(hex, 1, RSTART - 1) sprintf("%0" RLENGTH "d", 0) substr(hex, RSTART + RLENGTH)
    if (NF != 2 || hex !~ /^([0-9a-f][0-9a-f])*$/) {
        printf "%s: malformed bytecode\n", label
        bad++
        next
    }
    objects++
    n = length(hex) / 2
    if (n == 0) { empty++; next }

    split("", b)
    for (i = 0; i < n; i++) b[i] = HEXBYTE[substr(hex, 2 * i + 1, 2)]

    codeLen = codeLength()
    split("", TARGET)
    while (sweep(label, codeLen, 0) > 0) {}
    findings += sweep(label, codeLen, 1)
}

END {
    printf "london-guard: %d bytecode objects scanned (%d empty), %d post-London instructions", objects, empty, findings
    if (bad) printf ", %d malformed", bad
    printf "\n"
    if (bad || objects == 0) exit 2
    exit findings ? 1 : 0
}
