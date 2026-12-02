# shellcheck shell=bash
# Sourced by the scripts: errors, step outputs, and where the releases of
# git-native-issuez are, in the order tried: GitHub, then the copy on
# Codeberg (releases of codeberg.org/EuroZig/issuez-sync tagged
# git-native-issuez-v<version>: the minimal builds and SHA256SUMS), so a
# run goes on while GitHub is down. Each source is a download URL with
# {v} for the version.

die() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >>"$GITHUB_OUTPUT"; }

defaults='https://github.com/EuroZig/git-native-issuez/releases/download/v{v}'
defaults+=' https://codeberg.org/EuroZig/issuez-sync/releases/download/git-native-issuez-v{v}'
# shellcheck disable=SC2034 # used by the scripts that source this
read -ra release_sources <<<"${ISSUEZ_SYNC_RELEASES:-$defaults}"

# The latest version (0.6.0) at source $1: GitHub's /releases/latest
# redirects to its tag; on a Forgejo, the highest of the tags it copied.
latest_at() {
    local repo=${1%%/releases/download/*} tag=${1#*/releases/download/} found
    local prefix=${tag%%"{v}"*}
    case "$repo" in
    https://github.com/*)
        found=$(curl -fsSLI --retry 2 -o /dev/null -w '%{url_effective}' "$repo/releases/latest") ||
            return 1
        found=${found##*/tag/}
        [[ "$found" == "$prefix"* ]] || return 1
        found=${found#"$prefix"}
        ;;
    https://*/*/*)
        local host=${repo#https://}
        found=$(curl -fsSL --retry 2 \
            "https://${host%%/*}/api/v1/repos/${host#*/}/releases?draft=false&pre-release=false&limit=50" |
            grep -o "\"tag_name\": *\"${prefix}[0-9]*\.[0-9]*\.[0-9]*\"" |
            sed -e 's/.*"\([^"]*\)"$/\1/' -e "s/^$prefix//" |
            sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1) || return 1
        ;;
    *) return 1 ;;
    esac
    [[ "$found" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    echo "$found"
}
