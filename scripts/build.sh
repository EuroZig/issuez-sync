#!/usr/bin/env bash
# git-issue from $SRC into $DIR: the minimal flavor, as releases build it.
set -euo pipefail

cd "$SRC"
# For any CPU of the architecture: the build is cached, and the next run
# may get a runner with an older CPU (else "Illegal instruction").
zig build -Dminimal -Doptimize=ReleaseSafe -Dcpu=baseline --prefix "$DIR"
rm -rf "$SRC"
