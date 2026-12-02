#!/usr/bin/env bash
# scripts/install.sh against two sources on disk: the first has nothing,
# so the release comes from the second; a wrong, malformed or missing
# checksum is refused.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
archive=git-native-issuez-9.9.9-minimal-x86_64-linux.tar.gz
pub="$tmp/pub/releases/download/git-native-issuez-v9.9.9"
mkdir -p "$pub" "$tmp/pkg/git-native-issuez/bin"
printf '#!/bin/sh\necho git-issue version 9.9.9\n' >"$tmp/pkg/git-native-issuez/bin/git-issue"
chmod +x "$tmp/pkg/git-native-issuez/bin/git-issue"
tar -czf "$pub/$archive" -C "$tmp/pkg" git-native-issuez
sum() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
(cd "$pub" && sum "$archive" >SHA256SUMS)

failed=0
run() {
    local sources="file://$tmp/missing/releases/download/v{v}"
    sources+=" file://$tmp/pub/releases/download/git-native-issuez-v{v}"
    env ISSUEZ_SYNC_RELEASES="$sources" KIND=release VERSION=9.9.9 ARCHIVE="$archive" \
        DIR="$tmp/out-$1" GITHUB_OUTPUT="$tmp/out" GITHUB_PATH="$tmp/path" \
        bash "$here/scripts/install.sh" >"$tmp/log" 2>&1
}
if run ok && [ -x "$tmp/out-ok/bin/git-issue" ] && grep -q "from file://$tmp/pub" "$tmp/log" &&
    grep -qx "version=9.9.9" "$tmp/out" && grep -qx "$tmp/out-ok/bin" "$tmp/path"; then
    echo "ok   the second source when the first has nothing"
else
    echo "FAIL the second source"; sed 's/^/    /' "$tmp/log"; failed=1
fi
for line in "$(printf '%064d' 0)  $archive" "0000  $archive" "" ; do
    echo "$line" >"$pub/SHA256SUMS"
    if ! run bad && grep -q "does not match" "$tmp/log"; then
        echo "ok   refused: SHA256SUMS ${line:0:8}..."
    else
        echo "FAIL accepted: SHA256SUMS $line"; sed 's/^/    /' "$tmp/log"; failed=1
    fi
    if [ -e "$tmp/out-bad" ]; then echo "FAIL a refused release left $tmp/out-bad"; failed=1; fi
done
exit $failed
