#!/usr/bin/env bash
# scripts/mirror.sh's choice of run, against a stub git-issue that
# records its arguments: each case's event, inputs and the command run.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/repo"
cat >"$tmp/bin/git-issue" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = "mirror trust" ] && exit 0
echo "$*" >>"$CALLS"
echo '{"pulled":[],"pushed":[]}'
STUB
chmod +x "$tmp/bin/git-issue"
git -C "$tmp/repo" init -q
printf '[mirror "github"]\n\turl = github:acme/app\n' >"$tmp/repo/.gitissuez"

failed=0
# check <name> <want exit> <want command, or - for none> <event> <json> [VAR=value...]
check() {
    local name=$1 want_code=$2 want=$3 ev=$4 json=$5
    shift 5
    echo "$json" >"$tmp/event.json"
    : >"$tmp/calls"
    : >"$tmp/out"
    local code=0
    (cd "$tmp/repo" && env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" \
        GITHUB_OUTPUT="$tmp/out" GITHUB_EVENT_NAME="$ev" GITHUB_EVENT_PATH="$tmp/event.json" \
        GITHUB_ACTOR=octo RUNNER_TEMP="$tmp" GITHUB_ACTION_PATH="$here" \
        INPUT_TOKENS= INPUT_TOKEN= INPUT_ARGS= INPUT_MODE=auto INPUT_ISSUE= \
        INPUT_DRY_RUN=false INPUT_CONFIRM=false INPUT_FULL_SCHEDULE="41 3 * * *" \
        INPUT_SKIP_ACTOR=acme-mirror INPUT_FAIL_ON_RETRY=false \
        INPUT_GIT_USER_NAME=x INPUT_GIT_USER_EMAIL=x@example.org \
        "$@" bash "$here/scripts/mirror.sh" >"$tmp/log" 2>&1) || code=$?
    local got
    got=$(cat "$tmp/calls")
    [ -n "$got" ] || got=-
    if [ "$code" != "$want_code" ] || [ "$got" != "$want" ]; then
        echo "FAIL $name: exit $code, ran: $got (want exit $want_code, $want)"
        sed 's/^/    /' "$tmp/log"
        failed=1
    else
        echo "ok   $name"
    fi
}

issue=https://github.com/acme/app/issues/3
check "auto: the full schedule" 0 "mirror --json --full" schedule '{"schedule":"41 3 * * *"}'
check "auto: another schedule" 0 "mirror --json" schedule '{"schedule":"17 * * * *"}'
check "auto: an issue's event" 0 "mirror --json --issue $issue" issues "{\"issue\":{\"html_url\":\"$issue\"}}"
check "auto: a pull request's comment" 0 - issue_comment \
    "{\"issue\":{\"html_url\":\"$issue\",\"pull_request\":{}}}"
check "auto: dispatched issues" 0 \
    "mirror --json --issue https://codeberg.org/a/b/issues/5 --issue https://codeberg.org/a/b/issues/6" \
    repository_dispatch \
    '{"client_payload":{"issues":["https://codeberg.org/a/b/issues/5","https://codeberg.org/a/b/issues/6"]}}'
check "auto: a dispatched non-URL" 1 - repository_dispatch '{"client_payload":{"issue":"--full"}}'
check "auto: by hand, full and dry-run" 0 "mirror --json --full --dry-run" workflow_dispatch \
    '{"inputs":{"full":"true","dry-run":true}}'
check "auto: by hand, one issue" 0 "mirror --json --issue #12" workflow_dispatch \
    '{"inputs":{"issue":"#12"}}'
check "auto: by hand, nothing" 0 "mirror --json" workflow_dispatch '{"inputs":{}}'
check "auto: issue given" 0 "mirror --json --issue github#3" push '{}' INPUT_ISSUE="github#3"
check "full on an issue's event" 0 "mirror --json --full" issues \
    "{\"issue\":{\"html_url\":\"$issue\"}}" INPUT_MODE=full
check "incremental on the full schedule" 0 "mirror --json" schedule \
    '{"schedule":"41 3 * * *"}' INPUT_MODE=incremental
check "issue, several, globs kept" 0 "mirror --json --issue codeberg#5 --issue 8a1c --issue *" \
    schedule '{}' INPUT_MODE=issue INPUT_ISSUE="codeberg#5
 8a1c *"
check "issue without one" 1 - schedule '{}' INPUT_MODE=issue
check "issue with mode full" 1 - schedule '{}' INPUT_MODE=full INPUT_ISSUE="#3"
check "an option as an issue" 1 - push '{}' INPUT_ISSUE=-x
check "an unknown mode" 1 - push '{}' INPUT_MODE=bogus
check "dry-run and args" 0 "mirror --json --dry-run --max-writes 5" push '{}' \
    INPUT_MODE=incremental INPUT_DRY_RUN=true INPUT_ARGS="--max-writes 5"
check "skip-actor" 0 - issues "{\"issue\":{\"html_url\":\"$issue\"}}" GITHUB_ACTOR=acme-mirror
exit "$failed"
