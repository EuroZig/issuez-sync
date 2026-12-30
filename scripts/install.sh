#!/usr/bin/env bash
# git-issue in $DIR on PATH: HEAD's build is there already (cached or just
# built); a release's minimal flavor is downloaded, checked against its
# SHA256SUMS, unless a runner that keeps its tool cache (self-hosted) has
# it from an earlier run. Output: version.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

if [ -x "$DIR/bin/git-issue" ]; then
    :
elif [ "$KIND" != release ]; then
    die "no git-issue in $DIR: the build failed"
else
    # Next to $DIR, so the finished install moves in at once: a run cut
    # short leaves no half-extracted git-issue for the next to take.
    mkdir -p "$(dirname "$DIR")"
    tmp=$(mktemp -d "$(dirname "$DIR")/.download.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    command -v sha256sum >/dev/null || sha256sum() { shasum -a 256 "$@"; }
    # The archive and its SHA256SUMS from one source, the first that has both.
    fetched=
    for src in "${release_sources[@]}"; do
        base=${src//"{v}"/$VERSION}
        if curl -fsSL --proto '=https,file' --retry 3 -o "$tmp/$ARCHIVE" "$base/$ARCHIVE" &&
            curl -fsSL --proto '=https,file' --retry 3 -o "$tmp/SHA256SUMS" "$base/SHA256SUMS"; then
            fetched=${base%%/releases/*}
            break
        fi
        echo "::warning::could not download release $VERSION from $base"
    done
    [ -n "$fetched" ] || die "could not download release $VERSION"
    # Compared here: `shasum -c` (macOS) passes a line it can't read.
    want=$(awk -v f="$ARCHIVE" '$2 == f || $2 == "*" f { print $1 }' "$tmp/SHA256SUMS")
    got=$(sha256sum "$tmp/$ARCHIVE" | cut -d' ' -f1)
    if ! [[ "$want" =~ ^[0-9a-f]{64}$ ]] || [ "$want" != "$got" ]; then
        die "$ARCHIVE does not match the release's SHA256SUMS"
    fi
    mkdir "$tmp/pkg"
    tar -xzf "$tmp/$ARCHIVE" --strip-components=1 -C "$tmp/pkg"
    rm -rf "$DIR"
    mv "$tmp/pkg" "$DIR"
    echo "Downloaded $ARCHIVE from $fetched"
fi

version=$("$DIR/bin/git-issue" version)
version=${version#git-issue version }
echo "$DIR/bin" >>"$GITHUB_PATH"
out version "$version"
echo "Installed git-issue $version"
