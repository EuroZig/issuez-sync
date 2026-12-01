#!/usr/bin/env bash
# git issue mirror in the checked-out repository, set up as a CI run
# needs it: the tokens, trust, a git identity. Outputs: exit-code,
# changed, result.
set -euo pipefail
: "${INPUT_TOKENS?}" "${INPUT_TOKEN?}" "${INPUT_ARGS?}" "${INPUT_MODE:=auto}"
: "${INPUT_ISSUE:=}" "${INPUT_DRY_RUN:=false}" "${INPUT_CONFIRM:=false}"
: "${INPUT_FULL_SCHEDULE:=}" "${INPUT_SKIP_ACTOR:=}"

die() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >> "$GITHUB_OUTPUT"; }
trim() {
    local s=$1
    s=${s#"${s%%[![:space:]]*}"}
    printf '%s' "${s%"${s##*[![:space:]]}"}"
}
nothing() {
    echo "$1"
    out mode none
    out exit-code 0
    out changed false
    exit 0
}
bool() {
    case "$2" in
    true | false) ;;
    *) die "$1 must be true or false, not $2" ;;
    esac
}

case "$INPUT_MODE" in
auto | incremental | full | issue) ;;
*) die "mode must be auto, incremental, full or issue, not $INPUT_MODE" ;;
esac
bool dry-run "$INPUT_DRY_RUN"
bool confirm "$INPUT_CONFIRM"

# A dedicated mirror account's writes start workflows: its own runs end here.
if [ -n "$INPUT_SKIP_ACTOR" ] && [ "${GITHUB_ACTOR:-}" = "$INPUT_SKIP_ACTOR" ]; then
    nothing "Started by $INPUT_SKIP_ACTOR, the mirror's own account: nothing to mirror"
fi

event=${GITHUB_EVENT_PATH:-}
have_event=false
if command -v jq >/dev/null && [ -f "$event" ]; then have_event=true; fi
field() { jq -r "$1" "$event"; }

# The issues to mirror, each as `git issue mirror --issue` takes it: a
# URL on a mirror's forge, <mirror>#<n>, or one here (an ID prefix, #n).
issues=()
add_issue() {
    local i
    i=$(trim "$1")
    [ -n "$i" ] || return 0
    case "$i" in
    -*) die "issue: $i isn't an issue" ;;
    esac
    issues+=("$i")
}
while IFS= read -r line || [ -n "$line" ]; do
    read -ra words <<<"$line"
    for i in ${words[@]+"${words[@]}"}; do add_issue "$i"; done
done <<<"$INPUT_ISSUE"

# The event's issues: an issues or issue_comment event's, a
# repository_dispatch's client_payload.issue or .issues (another forge's
# workflow, docs in README.md), a manual run's `issue` input.
event_issues() {
    $have_event || return 0
    case "${GITHUB_EVENT_NAME:-}" in
    issues | issue_comment)
        if [ "$(field '.issue.pull_request != null')" = true ]; then
            nothing "A pull request's comment: nothing to mirror"
        fi
        add_issue "$(field '.issue.html_url // empty')"
        ;;
    repository_dispatch)
        while IFS= read -r u; do
            [ -n "$u" ] || continue
            case "$u" in
            https://*/issues/[0-9]*) ;;
            *) die "client_payload: $u isn't an issue's URL (https://.../issues/<n>)" ;;
            esac
            add_issue "$u"
        done < <(field '(.client_payload.issue // empty), (.client_payload.issues // [])[]')
        ;;
    workflow_dispatch)
        add_issue "$(field '.inputs.issue // empty')"
        ;;
    esac
}

# A manual run's input, when the workflow declares it.
dispatched() {
    $have_event && [ "${GITHUB_EVENT_NAME:-}" = workflow_dispatch ] &&
        [ "$(jq -r --arg n "$1" '.inputs[$n] // false | tostring' "$event")" = true ]
}

# auto: what the event says. An issue's event or an `issue` input: those
# issues; the schedule full-schedule names, or a manual run with `full`:
# full; else incremental.
mode=$INPUT_MODE
if [ "$mode" = auto ]; then
    [ ${#issues[@]} -gt 0 ] || event_issues
    if [ ${#issues[@]} -gt 0 ]; then
        mode=issue
    else
        mode=incremental
        if $have_event; then
            case "${GITHUB_EVENT_NAME:-}" in
            schedule)
                cron=$(trim "$(field '.schedule // empty')")
                full=$(trim "$INPUT_FULL_SCHEDULE")
                if [ -n "$full" ] && [ "$cron" = "$full" ]; then mode=full; fi
                ;;
            workflow_dispatch)
                if dispatched full; then mode=full; fi
                ;;
            esac
        elif [ -n "$INPUT_FULL_SCHEDULE" ] || [ "${GITHUB_EVENT_NAME:-}" != schedule ]; then
            echo "::notice::no jq: the event isn't read, an incremental run"
        fi
    fi
elif [ "$mode" = issue ] && [ ${#issues[@]} -eq 0 ]; then
    event_issues
    [ ${#issues[@]} -gt 0 ] || die "mode issue: give the issue (input issue), or run on an issue's event"
fi
[ "$mode" = issue ] || [ ${#issues[@]} -eq 0 ] ||
    die "issue is set: use mode issue or auto, not $mode"

only=()
case "$mode" in
issue)
    for i in "${issues[@]}"; do only+=(--issue "$i"); done
    url=$(IFS=,; echo "${issues[*]}")
    echo "Mode issue: ${url//,/, }"
    ;;
full)
    only=(--full)
    echo "Mode full: every issue on every forge"
    ;;
incremental) echo "Mode incremental: what changed on each forge since the last run" ;;
esac
dry=$INPUT_DRY_RUN
confirm=$INPUT_CONFIRM
if [ "$INPUT_MODE" = auto ]; then
    if dispatched dry-run; then dry=true; fi
    if dispatched confirm; then confirm=true; fi
fi
if [ "$dry" = true ]; then only+=(--dry-run); fi
if [ "$confirm" = true ]; then only+=(--confirm); fi
out mode "$mode"

git rev-parse --git-dir >/dev/null 2>&1 ||
    die "$PWD is not a git repository: check it out first (actions/checkout)"
[ -f .gitissuez ] || die "there is no .gitissuez in $PWD: it names the mirrors"

# Trusting is what keeps a mirror pointing where the repository's owners
# said: a pull request's .gitissuez could point one at another repository,
# and the job's token would write there.
case "${GITHUB_EVENT_NAME:-}" in
pull_request | pull_request_target | pull_request_review | pull_request_review_comment)
    die "issuez-sync doesn't run for pull requests (event $GITHUB_EVENT_NAME): use schedule, push or workflow_dispatch"
    ;;
esac

if ! git config user.name >/dev/null; then git config user.name "$INPUT_GIT_USER_NAME"; fi
if ! git config user.email >/dev/null; then git config user.email "$INPUT_GIT_USER_EMAIL"; fi

# The job's token, for mirrors on the forge the workflow runs on.
if [ -n "$INPUT_TOKEN" ]; then
    echo "::add-mask::$INPUT_TOKEN"
    if [ "${FORGEJO_ACTIONS:-}" = true ] || [ "${GITEA_ACTIONS:-}" = true ]; then
        export GITEA_TOKEN="${GITEA_TOKEN:-$INPUT_TOKEN}"
        export GITEA_INSTANCE_URL="${GITEA_INSTANCE_URL:-$GITHUB_SERVER_URL}"
    elif [ "${GITHUB_SERVER_URL:-https://github.com}" = https://github.com ]; then
        export GH_TOKEN="${GH_TOKEN:-$INPUT_TOKEN}"
    else
        export GH_ENTERPRISE_TOKEN="${GH_ENTERPRISE_TOKEN:-$INPUT_TOKEN}"
    fi
fi

# A mirror's own token: its own variable, which its tokenEnv names.
n=0
while IFS= read -r line || [ -n "$line" ]; do
    line=$(trim "$line")
    [ -n "$line" ] && [ "${line:0:1}" != "#" ] || continue
    [ "${line#*:}" != "$line" ] || die "tokens: one \"<mirror>: <token>\" per line"
    name=$(trim "${line%%:*}")
    token=$(trim "${line#*:}")
    [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "tokens: \"$name\" isn't a mirror name"
    git config -f .gitissuez --get "mirror.$name.url" >/dev/null ||
        echo "::warning::tokens: .gitissuez has no [mirror \"$name\"]"
    if [ -z "$token" ]; then
        echo "::warning::tokens: $name's token is empty (a secret that isn't set?)"
        continue
    fi
    echo "::add-mask::$token"
    n=$((n + 1))
    export "ISSUEZ_SYNC_TOKEN_$n=$token"
    git config "issue.mirror.$name.tokenEnv" "ISSUEZ_SYNC_TOKEN_$n"
done <<<"$INPUT_TOKENS"

git issue mirror trust

read -ra args <<<"$INPUT_ARGS"
for a in ${args[@]+"${args[@]}"}; do [ "$a" = --dry-run ] && dry=true; done
result="$RUNNER_TEMP/issuez-sync-result.json"
set +e
git issue mirror --json ${only[@]+"${only[@]}"} ${args[@]+"${args[@]}"} >"$result"
code=$?
set -e
out exit-code "$code"
{
    echo "result<<ISSUEZ_SYNC_EOF"
    cat "$result"
    echo
    echo "ISSUEZ_SYNC_EOF"
} >>"$GITHUB_OUTPUT"

if [ -s "$result" ] && command -v jq >/dev/null; then
    changed=$(jq -r '
        [.pulled[] | .imported + .applied + .kept_here + .linked + .transferred]
        + [.pushed[] | .writes] | add // 0 | . > 0' "$result")
    out changed "$changed"
    "$GITHUB_ACTION_PATH/scripts/summary.sh" "$result" "$code" "$dry" "${url:-}" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
elif [ -s "$result" ]; then
    { echo '### issuez-sync'; echo; echo '```json'; cat "$result"; echo '```'; } \
        >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
fi

case "$code" in
0) ;;
75)
    msg="git issue mirror stopped early (rate limit, write budget or another run); the next run goes on"
    if [ "$INPUT_FAIL_ON_RETRY" = true ]; then die "$msg"; fi
    echo "::warning::$msg"
    ;;
2) die "git issue mirror: the setup (see above), or deletes held by mirrors.maxDeletes" ;;
*) die "git issue mirror failed (exit $code); what landed stays" ;;
esac
