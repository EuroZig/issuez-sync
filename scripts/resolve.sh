#!/usr/bin/env bash
# Which git-issue to install and where. Outputs: kind (release or head),
# version, archive (a release's), sha (HEAD's commit), dir, cache-key.
set -euo pipefail

repo=EuroZig/git-native-issuez
die() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >> "$GITHUB_OUTPUT"; }

case "$(uname -s)" in
Linux) os=linux ;;
Darwin) os=macos ;;
*) die "issuez-sync runs on Linux and macOS runners, not $(uname -s)" ;;
esac
case "$(uname -m)" in
x86_64 | amd64) arch=x86_64 ;;
aarch64 | arm64) arch=aarch64 ;;
*) die "there is no git-native-issuez release for $(uname -m)" ;;
esac

root="${RUNNER_TOOL_CACHE:-$RUNNER_TEMP}/issuez-sync"
version=${INPUT_VERSION:-latest}

if [ "$version" = HEAD ]; then
    ref=${INPUT_REF:-main}
    [[ "$ref" =~ ^[A-Za-z0-9._/-]+$ ]] && [[ "$ref" != -* ]] ||
        die "ref must be a branch name, not $ref"
    sha=$(git ls-remote "https://github.com/$repo" "refs/heads/$ref" | cut -f1)
    [ -n "$sha" ] || die "could not find $repo's branch $ref"
    echo "HEAD of $ref is $sha"
    out kind head
    out version HEAD
    out sha "$sha"
    out dir "$root/head-$sha/$arch-$os"
    out cache-key "issuez-sync-head-$sha-$arch-$os-baseline"
    exit 0
fi

if [ "$version" = latest ]; then
    url=$(curl -fsSLI --retry 3 -o /dev/null -w '%{url_effective}' \
        "https://github.com/$repo/releases/latest") || die "could not find the latest release"
    version=${url##*/v}
    echo "The latest release is $version"
fi
version=${version#v}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "version must be latest, HEAD or a release like 0.6.0, not $INPUT_VERSION"

out kind release
out version "$version"
out archive "git-native-issuez-$version-minimal-$arch-$os.tar.gz"
out dir "$root/$version/$arch-$os"
