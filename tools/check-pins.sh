#!/usr/bin/env bash
# Check that every dependency is pinned (see "Dependencies" in docs/design.md):
#
# - foundry.lock and .gitmodules name the same libraries;
# - each library's gitlink equals the commit in foundry.lock, and the checkout
#   in lib/ is at that commit;
# - the Foundry image in the Makefile is a version tag plus an image digest;
# - foundry.toml pins an exact solc version and the London target;
# - every GitHub Action is referenced by a full commit hash.
#
# Exit status: 0 when everything is pinned, 1 otherwise.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
problems=0

fail() {
    echo "check-pins: $*"
    problems=$((problems + 1))
}

# foundry.lock as "<path> <tag> <rev>" lines. Foundry writes it in a fixed
# layout: a path key, then the tag name, then the revision.
lock_entries="$(awk '
    /^  "[^"]+": \{$/ { split($0, q, "\""); path = q[2] }
    /"name":/ { split($0, q, "\""); name = q[4] }
    /"rev":/ { split($0, q, "\""); print path, name, q[4] }' foundry.lock)"
lock_paths="$(printf '%s\n' "$lock_entries" | awk 'NF { print $1 }' | LC_ALL=C sort)"
module_paths="$(git config -f .gitmodules --get-regexp '^submodule\..*\.path$' | awk '{ print $2 }' | LC_ALL=C sort)"

if [[ "$lock_paths" != "$module_paths" ]]; then
    fail "foundry.lock and .gitmodules list different libraries:"
    diff <(printf '%s\n' "$lock_paths") <(printf '%s\n' "$module_paths") | sed 's/^/    /' || true
fi

while read -r path tag rev; do
    [[ -n "$path" ]] || continue
    if [[ ! "$rev" =~ ^[0-9a-f]{40}$ ]]; then
        fail "$path: foundry.lock revision '$rev' is not a full commit hash"
        continue
    fi
    gitlink="$(git ls-files -s -- "$path" | awk '$1 == "160000" { print $2 }')"
    if [[ "$gitlink" != "$rev" ]]; then
        fail "$path: gitlink ${gitlink:-missing} differs from foundry.lock $tag ($rev)"
    fi
    checkout="$(git -C "$path" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$checkout" != "$rev" ]]; then
        fail "$path: checked out at ${checkout:-nothing}, want $tag ($rev); run make deps"
    fi
done <<<"$lock_entries"

image="$(sed -nE 's/^FOUNDRY_IMAGE \?= *//p' Makefile)"
if [[ ! "$image" =~ ^ghcr\.io/foundry-rs/foundry:v[0-9]+\.[0-9]+\.[0-9]+@sha256:[0-9a-f]{64}$ ]]; then
    fail "Makefile: FOUNDRY_IMAGE '$image' is not a version tag pinned by digest"
fi

grep -qE '^solc_version = "[0-9]+\.[0-9]+\.[0-9]+"$' foundry.toml ||
    fail "foundry.toml: solc_version is not an exact version"
grep -qE '^evm_version = "london"$' foundry.toml ||
    fail "foundry.toml: evm_version is not london"

workflows=(.github/workflows/*.yml)
if [[ ! -e "${workflows[0]}" ]]; then
    fail "no workflow in .github/workflows"
else
    while IFS= read -r line; do
        fail "unpinned action: $line"
    done < <(grep -nE '^[[:space:]-]*uses:' "${workflows[@]}" | grep -vE 'uses:[[:space:]]*[^@[:space:]]+@[0-9a-f]{40}([[:space:]]|$)' || true)
fi

if [[ "$problems" != 0 ]]; then
    echo "check-pins: $problems problem(s)"
    exit 1
fi
echo "check-pins: $(printf '%s\n' "$lock_entries" | grep -c .) libraries, Foundry image, solc and actions are pinned"
