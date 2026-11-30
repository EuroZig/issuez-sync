#!/usr/bin/env bash
# main at $SHA, for a HEAD build. Outputs: dir, zig-version (its
# build.zig.zon's minimum_zig_version).
set -euo pipefail

repo=EuroZig/git-native-issuez
die() { echo "::error::$*"; exit 1; }

src="$RUNNER_TEMP/issuez-sync-src"
rm -rf "$src"
git init -q "$src"
git -C "$src" fetch -q --depth 1 "https://github.com/$repo" "$SHA" || die "could not fetch $SHA"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD

zig=$(sed -n 's/^ *\.minimum_zig_version = "\(.*\)",$/\1/p' "$src/build.zig.zon")
[ -n "$zig" ] || die "no minimum_zig_version in build.zig.zon"
echo "dir=$src" >> "$GITHUB_OUTPUT"
echo "zig-version=$zig" >> "$GITHUB_OUTPUT"
