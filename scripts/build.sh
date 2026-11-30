#!/usr/bin/env bash
# git-issue from $SRC into $DIR: the minimal flavor, as releases build it.
set -euo pipefail

cd "$SRC"
zig build -Dminimal -Doptimize=ReleaseSafe --prefix "$DIR"
rm -rf "$SRC"
