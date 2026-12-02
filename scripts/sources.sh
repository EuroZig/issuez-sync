# shellcheck shell=bash
# Where git-native-issuez is published, in the order tried: GitHub, then
# its copy on Codeberg (the same main, tags and releases), so a run goes
# on while either is down. Sourced by the other scripts.
# shellcheck disable=SC2034
read -ra sources <<<"${ISSUEZ_SYNC_SOURCES:-https://github.com/EuroZig/git-native-issuez https://codeberg.org/EuroZig/git-native-issuez}"

# The latest release's version (0.6.0) on source $1: GitHub's
# /releases/latest redirects to its tag; a Forgejo API names it.
latest_at() {
    local url
    case "$1" in
    https://github.com/*)
        url=$(curl -fsSLI --retry 2 -o /dev/null -w '%{url_effective}' "$1/releases/latest") || return 1
        url=${url##*/tag/}
        ;;
    https://*)
        local host=${1#https://} path
        path=${host#*/}
        host=${host%%/*}
        url=$(curl -fsSL --retry 2 "https://$host/api/v1/repos/$path/releases/latest" |
            sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p') || return 1
        ;;
    *) return 1 ;;
    esac
    url=${url#v}
    [[ "$url" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    echo "$url"
}
