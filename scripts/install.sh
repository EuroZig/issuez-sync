#!/usr/bin/env bash
# A release's minimal flavor (git-issue, the CLI) into $DIR, checked
# against the release's SHA256SUMS. A runner that keeps its tool cache
# (self-hosted) downloads each version once.
set -euo pipefail

die() { echo "::error::$*"; exit 1; }
# shellcheck source-path=SCRIPTDIR source=sources.sh
. "$(dirname "$0")/sources.sh"

if [ -x "$DIR/bin/git-issue" ]; then
    echo "git-issue $VERSION is in $DIR already"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
command -v sha256sum >/dev/null || sha256sum() { shasum -a 256 "$@"; }
# The archive and its SHA256SUMS from one source, the first that has both.
fetched=
for src in "${release_sources[@]}"; do
    rm -f "$tmp/$ARCHIVE" "$tmp/SHA256SUMS"
    if curl -fsSL --proto '=https,file' --retry 3 -o "$tmp/$ARCHIVE" \
        "$(release_url "$src" "$VERSION" "$ARCHIVE")" &&
        curl -fsSL --proto '=https,file' --retry 3 -o "$tmp/SHA256SUMS" \
            "$(release_url "$src" "$VERSION" SHA256SUMS)"; then
        fetched=$src
        break
    fi
    echo "::warning::could not download release $VERSION from $src"
done
[ -n "$fetched" ] || die "could not download release $VERSION"
# Compared here: `shasum -c` (macOS) passes a line it can't read.
want=$(awk -v f="$ARCHIVE" '$2 == f || $2 == "*" f { print $1 }' "$tmp/SHA256SUMS")
got=$(sha256sum "$tmp/$ARCHIVE" | cut -d' ' -f1)
if ! [[ "$want" =~ ^[0-9a-f]{64}$ ]] || [ "$want" != "$got" ]; then
    die "$ARCHIVE does not match the release's SHA256SUMS"
fi
echo "Downloaded $ARCHIVE from ${fetched%%/releases/*}"

mkdir -p "$DIR"
tar -xzf "$tmp/$ARCHIVE" --strip-components=1 -C "$DIR"
