#!/usr/bin/env bash
# main at $SHA, for a HEAD build. Outputs: dir, zig-version (its
# build.zig.zon's minimum_zig_version).
set -euo pipefail

die() { echo "::error::$*"; exit 1; }
# shellcheck source-path=SCRIPTDIR source=sources.sh
. "$(dirname "$0")/sources.sh"

src="$RUNNER_TEMP/issuez-sync-src"
rm -rf "$src"
git init -q "$src"
fetched=
for from in "${sources[@]}"; do
    git -C "$src" fetch -q --depth 1 "$from" "$SHA" && fetched=$from && break
    echo "::warning::could not fetch $SHA from $from"
done
[ -n "$fetched" ] || die "could not fetch $SHA"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD

zig=$(sed -n 's/^ *\.minimum_zig_version = "\(.*\)",$/\1/p' "$src/build.zig.zon")
[ -n "$zig" ] || die "no minimum_zig_version in build.zig.zon"
echo "dir=$src" >> "$GITHUB_OUTPUT"
echo "zig-version=$zig" >> "$GITHUB_OUTPUT"
