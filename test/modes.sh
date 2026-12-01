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
        INPUT_TOKENS= INPUT_TOKEN= INPUT_ARGS= INPUT_MODE= INPUT_ISSUE= \
        INPUT_DRY_RUN=false INPUT_CONFIRM=false INPUT_SKIP_ACTOR=acme-mirror INPUT_FAIL_ON_RETRY=false \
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
check "logins" 0 "sync --json" push '{}' INPUT_MODE=incremental INPUT_LOGINS="github: mirror-bot"
login=$(git -C "$tmp/repo" config issue.mirror.github.login)
if [ "$login" != mirror-bot ]; then
    echo "FAIL logins: issue.mirror.github.login is '$login'"
    failed=1
else
    echo "ok   logins set the mirror's login"
fi
check "a login that isn't one" 1 - push '{}' INPUT_MODE=incremental INPUT_LOGINS="github: -x"
check "skip-actor" 0 - issues '{}' INPUT_MODE=issue INPUT_ISSUE="$issue" GITHUB_ACTOR=acme-mirror
exit "$failed"
