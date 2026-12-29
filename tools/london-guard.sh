#!/usr/bin/env bash
# London guard: fail if built bytecode contains an instruction that the London
# EVM does not define (PUSH0, TLOAD, TSTORE, MCOPY, BLOBHASH, BLOBBASEFEE, ...).
# The scanning rules are documented in tools/london-guard.awk.
#
# Usage:
#   tools/london-guard.sh [ARTIFACT_DIR ...]   scan Foundry artifacts (default: out)
#   tools/london-guard.sh --hex LABEL HEX      scan one bytecode given as hex
#
# Every artifact must carry both "bytecode" and "deployedBytecode"; anything
# else is an error, so that a change of the artifact format cannot turn the
# guard into a silent pass.
#
# Exit status: 0 clean, 1 post-London instructions found, 2 usage or input error.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
awk_program="$here/london-guard.awk"

usage() {
    sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

# Print "<artifact>#<field>\t<hex>" for both bytecode fields of every artifact.
artifact_records() {
    local dir file lines count
    count=0
    for dir in "$@"; do
        dir="${dir%/}"
        if [[ ! -d "$dir" ]]; then
            echo "london-guard: $dir: no such directory (run forge build first)" >&2
            return 2
        fi
        while IFS= read -r file; do
            lines="$(grep -oE '"(bytecode|deployedBytecode)"[[:space:]]*:[[:space:]]*\{[[:space:]]*"object"[[:space:]]*:[[:space:]]*"[^"]*"' "$file" || true)"
            if [[ "$(printf '%s\n' "$lines" | grep -c '^"bytecode"')" != 1 ||
                "$(printf '%s\n' "$lines" | grep -c '^"deployedBytecode"')" != 1 ]]; then
                echo "london-guard: $file: expected one bytecode and one deployedBytecode object" >&2
                return 2
            fi
            printf '%s\n' "$lines" |
                sed -E 's/^"([A-Za-z]+)".*"object"[[:space:]]*:[[:space:]]*"([^"]*)"$/\1\t\2/' |
                while IFS=$'\t' read -r field hex; do
                    printf '%s#%s\t%s\n' "$file" "$field" "$hex"
                done
            count=$((count + 1))
        done < <(find "$dir" -path "$dir/build-info" -prune -o -type f -name '*.json' -print | LC_ALL=C sort)
    done
    if [[ "$count" == 0 ]]; then
        echo "london-guard: no artifacts found in: $*" >&2
        return 2
    fi
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
fi

if [[ "${1:-}" == "--hex" ]]; then
    [[ $# == 3 ]] || usage
    printf '%s\t%s\n' "$2" "$3" | awk -f "$awk_program"
    exit $?
fi

if [[ $# == 0 ]]; then
    set -- out
fi

records="$(artifact_records "$@")" || exit 2
printf '%s\n' "$records" | awk -f "$awk_program"
