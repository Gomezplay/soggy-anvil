#!/usr/bin/env bash
# Runs the checks GitHub runs on every pull request:
#   1. luacheck: typos and accidental globals (a forgotten "local")
#   2. version: if anything in SoggyAnvil/ changed, the .toc version must be higher than before
#   3. sync simulation: fake guildmates logging in and out, also together with the version guildmates run now
#
# Usage, from anywhere in the repo:   bash tests/run.sh [base]
# base = the git ref to compare with (default: origin/main). Needs lua5.1 and luacheck.
set -uo pipefail
cd "$(dirname "$0")/.."

base="${1:-origin/main}"
failed=0

echo "== 1. luacheck"
if ! luacheck --no-color SoggyAnvil tests; then
    echo "FAILED: fix the warnings above (a new game function? add it to read_globals in .luacheckrc)"
    failed=1
fi

echo
echo "== 2. version (compared with $base)"
toc_version() { sed -n 's/^## Version:[[:space:]]*//p' | tr -d '\r[:space:]'; }
if ! git rev-parse --verify --quiet "$base^{commit}" >/dev/null; then
    echo "skipped: $base not found"
elif git diff --quiet "$base" -- SoggyAnvil; then
    echo "OK: nothing in SoggyAnvil/ changed, no new version needed"
else
    old="$(git show "$base:SoggyAnvil/SoggyAnvil.toc" 2>/dev/null | toc_version)"
    new="$(toc_version < SoggyAnvil/SoggyAnvil.toc)"
    highest="$(printf '%s\n%s\n' "$old" "$new" | sort -V | tail -n 1)"
    if [ -z "$new" ]; then
        echo "FAILED: no \"## Version:\" line in SoggyAnvil/SoggyAnvil.toc"
        failed=1
    elif [ "$new" = "$old" ] || [ "$highest" != "$new" ]; then
        echo "FAILED: SoggyAnvil/ changed but the version is $new (was $old)."
        echo "        Bump \"## Version:\" in SoggyAnvil/SoggyAnvil.toc - see the rule at the top of Core.lua."
        failed=1
    else
        echo "OK: $old -> $new"
    fi
fi

echo
echo "== 3. sync simulation"
old_dir="$(mktemp -d)"
trap 'rm -rf "$old_dir"' EXIT
if git show "$base:SoggyAnvil/Core.lua" > "$old_dir/Core.lua" 2>/dev/null; then
    echo "(the mixed-version scenario uses Core.lua from $base)"
    lua5.1 tests/sync_sim.lua SoggyAnvil "$old_dir" || failed=1
else
    lua5.1 tests/sync_sim.lua SoggyAnvil || failed=1
fi

echo
if [ "$failed" -ne 0 ]; then
    echo "Some checks FAILED."
    exit 1
fi
echo "All checks passed."