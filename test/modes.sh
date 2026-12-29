#!/usr/bin/env bash
# scripts/mirror.sh's run for each mode and its inputs, against a stub
# git-issue that records its arguments.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/repo"
cat >"$tmp/bin/git-issue" <<'STUB'
#!/usr/bin/env bash
# As git-native-issuez 0.7.0: no names and no --all is refused.
[ "$1 $2" = "mirror trust" ] && { [ "${3-}" = --all ] || exit 2; exit 0; }
if [ "$1 $2" = "sync --help" ]; then
    [ -z "${KNOWS_EVENT:-}" ] || echo "   --event <file>      The event's payload"
    exit 0
fi
echo "$*" >>"$CALLS"
env | grep '^ISSUEZ_SYNC_TOKEN_' >"${CALLS%/*}/env"
none='{"pulled":[],"pushed":[]}'
echo "${RESULT:-$none}"
exit "${CODE:-0}"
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
    : >"$tmp/summary"
    local code=0
    (cd "$tmp/repo" && env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" \
        GITHUB_OUTPUT="$tmp/out" GITHUB_EVENT_NAME="$ev" GITHUB_EVENT_PATH="$tmp/event.json" \
        GITHUB_ACTOR=octo RUNNER_TEMP="$tmp" GITHUB_STEP_SUMMARY="$tmp/summary" \
        INPUT_TOKENS= INPUT_TOKEN= INPUT_ARGS= INPUT_MODE= INPUT_ISSUE= \
        INPUT_DRY_RUN=false INPUT_CONFIRM=false INPUT_SKIP_ACTOR=acme-mirror INPUT_FAIL_ON_RETRY=false \
        INPUT_FAIL_ON_REFUSED=false \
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
check "incremental" 0 "sync --json" schedule '{}' INPUT_MODE=incremental
check "full" 0 "sync --json --full" schedule '{}' INPUT_MODE=full
check "issue" 0 "sync --json --issue $issue" issues '{}' INPUT_MODE=issue INPUT_ISSUE="$issue"
check "issue, with its event" 0 "sync --json --issue $issue --event $tmp/event.json" issues '{}' \
    INPUT_MODE=issue INPUT_ISSUE="$issue" KNOWS_EVENT=1
check "issue, a dispatch: no event" 0 "sync --json --issue $issue" repository_dispatch '{}' \
    INPUT_MODE=issue INPUT_ISSUE="$issue" KNOWS_EVENT=1
check "issue, several, globs kept" 0 "sync --json --issue codeberg#5 --issue 8a1c --issue *" \
    repository_dispatch '{}' INPUT_MODE=issue INPUT_ISSUE="codeberg#5
 8a1c *"
check "issue: a pull request's comment" 0 - issue_comment '{"issue":{"pull_request":{}}}' \
    INPUT_MODE=issue INPUT_ISSUE=https://github.com/acme/app/pull/4
check "issue: none named" 1 - workflow_dispatch '{}' INPUT_MODE=issue
check "issue: an option" 1 - workflow_dispatch '{}' INPUT_MODE=issue INPUT_ISSUE=--full
check "full with an issue" 1 - schedule '{}' INPUT_MODE=full INPUT_ISSUE="#3"
check "incremental with an issue" 1 - schedule '{}' INPUT_MODE=incremental INPUT_ISSUE="#3"
check "no mode" 1 - schedule '{}'
check "an unknown mode" 1 - schedule '{}' INPUT_MODE=auto
check "dry-run, confirm and args" 0 "sync --json --dry-run --confirm --max-writes 5" \
    workflow_dispatch '{}' INPUT_MODE=incremental INPUT_DRY_RUN=true INPUT_CONFIRM=true \
    INPUT_ARGS="--max-writes 5"
check "dry-run not a boolean" 1 - workflow_dispatch '{}' INPUT_MODE=full INPUT_DRY_RUN=yes
check "skip-actor" 0 - issues '{}' INPUT_MODE=issue INPUT_ISSUE="$issue" GITHUB_ACTOR=acme-mirror
check "fail-on-retry not a boolean" 1 - schedule '{}' INPUT_MODE=full INPUT_FAIL_ON_RETRY=yes
check "fail-on-refused not a boolean" 1 - schedule '{}' INPUT_MODE=full INPUT_FAIL_ON_REFUSED=yes
check "tokens" 0 "sync --json" schedule '{}' INPUT_MODE=incremental INPUT_TOKENS="
  # a comment
  github :  a:b c  "
grep -q "^ISSUEZ_SYNC_TOKEN_1=a:b c$" "$tmp/env" ||
    { echo "FAIL tokens: $(cat "$tmp/env")"; failed=1; }
check "tokens: no colon" 1 - schedule '{}' INPUT_MODE=incremental INPUT_TOKENS="github"

# The result: changed, the summary and the annotations.
# expect <name> <grep -x pattern> <file: out, log or summary>
expect() {
    if grep -qx -- "$2" "$tmp/$3"; then echo "ok   $1"; else
        echo "FAIL $1: no line $2 in $3"; sed 's/^/    /' "$tmp/$3"; failed=1
    fi
}
pull='{"target":"codeberg","imported":0,"applied":0,"kept_here":0,"linked":0,"transferred":0,"proposed":0}'
check "nothing changed" 0 "sync --json" schedule '{}' INPUT_MODE=incremental \
    RESULT="{\"pulled\":[$pull],\"pushed\":[],\"remote\":{\"merged\":{\"created\":0},\"pushed\":0}}"
expect "changed false" "changed=false" out
check "only the remote" 0 "sync --json" schedule '{}' INPUT_MODE=incremental \
    RESULT="{\"pulled\":[],\"pushed\":[],\"remote\":{\"merged\":{\"created\":7},\"pushed\":0}}"
expect "a fresh clone's merge isn't a change" "changed=false" out
check "a write" 0 "sync --json" schedule '{}' INPUT_MODE=incremental \
    RESULT="{\"pulled\":[],\"pushed\":[{\"repository\":\"github:acme/app\",\"writes\":2,\"failures\":[]}]}"
expect "changed true" "changed=true" out
fail='{"repository":"github:acme/app","writes":1,"created":1,"updated":0,"deleted":0,"failures":[{"id":"8a1c","number":4,"error":"Forbidden","problem":"no"}],"stopped":null,"problem":null}'
check "a failure" 1 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=1 \
    RESULT="{\"pulled\":[$pull],\"pushed\":[$fail],\"held\":[{\"target\":\"codeberg\",\"number\":9,\"what\":\"delete\"}],\"failures\":[],\"stopped\":null}"
expect "its annotation" "::error::github:acme/app 8a1c #4: Forbidden: no" log
expect "held, annotated" "::error::codeberg #9: delete, held by mirrors.maxDeletes (--confirm lets it through)" log
expect "the summary's row" "| github:acme/app | 1 | 0 | 0 | 1 |" summary
expect "the exit code" "exit-code=1" out
check "stopped early" 0 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=75 \
    RESULT='{"pulled":[],"pushed":[],"stopped":"RateLimited","problem":"wait"}'
expect "stopped, annotated" "::error::stopped: RateLimited: wait" log
check "stopped early, fail-on-retry" 1 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=75 \
    INPUT_FAIL_ON_RETRY=true RESULT='{"pulled":[],"pushed":[]}'
refused='{"pulled":[],"pushed":[],"failures":[{"target":"codeberg","number":5,"error":"Rejected","problem":"too many sub-issues","refused":true}],"stopped":null}'
check "only refused" 0 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=3 RESULT="$refused"
expect "refused, a warning" "::warning::codeberg #5: Rejected: too many sub-issues" log
expect "said in the summary" "Done, but a forge refused some items; the next run sends them again." summary
check "only refused, fail-on-refused" 1 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=3 \
    INPUT_FAIL_ON_REFUSED=true RESULT="$refused"
check "not JSON" 1 "sync --json" schedule '{}' INPUT_MODE=incremental CODE=1 RESULT='oops'
expect "kept as it came" "oops" summary
exit "$failed"
