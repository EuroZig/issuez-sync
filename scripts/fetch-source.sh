#!/usr/bin/env bash
# git-native-issuez at $SHA, for a HEAD build. Outputs: dir, zig-version
# (its build.zig.zon's minimum_zig_version).
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

src="$RUNNER_TEMP/issuez-sync-src"
rm -rf "$src"
git init -q "$src"
git -C "$src" fetch -q --depth 1 https://github.com/EuroZig/git-native-issuez "$SHA" ||
    die "could not fetch $SHA"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD

zig=$(sed -n 's/^ *\.minimum_zig_version = "\(.*\)",$/\1/p' "$src/build.zig.zon")
[ -n "$zig" ] || die "no minimum_zig_version in build.zig.zon"
out dir "$src"
out zig-version "$zig"
