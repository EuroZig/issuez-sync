#!/usr/bin/env bash
# A release's minimal flavor (git-issue, the CLI) into $DIR, checked
# against the release's SHA256SUMS. A runner that keeps its tool cache
# (self-hosted) downloads each version once.
set -euo pipefail

repo=EuroZig/git-native-issuez
die() { echo "::error::$*"; exit 1; }

if [ -x "$DIR/bin/git-issue" ]; then
    echo "git-issue $VERSION is in $DIR already"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base="https://github.com/$repo/releases/download/v$VERSION"
get() {
    curl -fsSL --proto '=https' --retry 3 -o "$tmp/$1" "$base/$1" ||
        die "could not download $1 from release $VERSION"
}

get "$ARCHIVE"
get SHA256SUMS
command -v sha256sum >/dev/null || sha256sum() { shasum -a 256 "$@"; }
(cd "$tmp" && awk -v f="$ARCHIVE" '$2 == f' SHA256SUMS | sha256sum -c -) ||
    die "$ARCHIVE does not match the release's SHA256SUMS"

mkdir -p "$DIR"
tar -xzf "$tmp/$ARCHIVE" --strip-components=1 -C "$DIR"
