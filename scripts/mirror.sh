#!/usr/bin/env bash
# git issue mirror in the checked-out repository, set up as a CI run
# needs it: the tokens, trust, a git identity. Outputs: exit-code,
# changed, result.
set -euo pipefail
: "${INPUT_TOKENS?}" "${INPUT_TOKEN?}" "${INPUT_ARGS?}" "${INPUT_SCOPE:=auto}"
: "${INPUT_FULL_SCHEDULE:=}" "${INPUT_SKIP_ACTOR:=}"

die() { echo "::error::$*"; exit 1; }
out() { echo "$1=$2" >> "$GITHUB_OUTPUT"; }
trim() {
    local s=$1
    s=${s#"${s%%[![:space:]]*}"}
    printf '%s' "${s%"${s##*[![:space:]]}"}"
}

case "$INPUT_SCOPE" in auto | all) ;; *) die "scope must be auto or all, not $INPUT_SCOPE" ;; esac

# A dedicated mirror account's writes start workflows: its own runs end here.
if [ -n "$INPUT_SKIP_ACTOR" ] && [ "${GITHUB_ACTOR:-}" = "$INPUT_SKIP_ACTOR" ]; then
    echo "Started by $INPUT_SKIP_ACTOR, the mirror's own account: nothing to mirror"
    out exit-code 0
    out changed false
    exit 0
fi

# What the run is for, from the event: the daily full listing, or the
# options a manual run was given (workflow_dispatch inputs full, dry-run,
# confirm, which the workflow declares).
event_args=()
if command -v jq >/dev/null && [ -f "${GITHUB_EVENT_PATH:-}" ]; then
    case "${GITHUB_EVENT_NAME:-}" in
    schedule)
        cron=$(trim "$(jq -r '.schedule // empty' "$GITHUB_EVENT_PATH")")
        full=$(trim "$INPUT_FULL_SCHEDULE")
        if [ -n "$full" ] && [ "$cron" = "$full" ]; then
            event_args+=(--full)
            echo "The full schedule ($cron): every issue on every forge"
        fi
        ;;
    workflow_dispatch)
        for name in full dry-run confirm; do
            on=$(jq -r --arg n "$name" '.inputs[$n] // false | tostring' "$GITHUB_EVENT_PATH")
            if [ "$on" = true ]; then
                event_args+=("--$name")
                echo "Run by hand with $name"
            fi
        done
        ;;
    esac
elif [ -n "$INPUT_FULL_SCHEDULE" ] || [ "${GITHUB_EVENT_NAME:-}" = workflow_dispatch ]; then
    echo "::notice::no jq: the run's full schedule and inputs aren't read"
fi

# An issues or issue_comment event names its issue: only that one, read
# by its number instead of listing every forge. A pull request's comment
# has nothing to mirror. A repository_dispatch names its issues in
# client_payload.issue or .issues (another forge's webhook or workflow,
# docs in README.md); without them, every issue.
only=()
if [ "$INPUT_SCOPE" = auto ]; then
    case "${GITHUB_EVENT_NAME:-}" in
    issues | issue_comment)
        if command -v jq >/dev/null && [ -f "${GITHUB_EVENT_PATH:-}" ]; then
            if [ "$(jq -r '.issue.pull_request != null' "$GITHUB_EVENT_PATH")" = true ]; then
                echo "A pull request's comment: nothing to mirror"
                out exit-code 0
                out changed false
                exit 0
            fi
            url=$(jq -r '.issue.html_url // empty' "$GITHUB_EVENT_PATH")
        fi
        if [ -n "${url:-}" ]; then
            only=(--issue "$url")
            echo "Only the event's issue: $url"
        else
            echo "::notice::the event's issue is unknown (no jq?): every issue"
        fi
        ;;
    repository_dispatch)
        if command -v jq >/dev/null && [ -f "${GITHUB_EVENT_PATH:-}" ]; then
            while IFS= read -r u; do
                [ -n "$u" ] || continue
                case "$u" in
                https://*/issues/[0-9]*) ;;
                *) die "client_payload: $u isn't an issue's URL (https://.../issues/<n>)" ;;
                esac
                only+=(--issue "$u")
                echo "Only the dispatched issue: $u"
                url=${url:+$url, }$u
            done < <(jq -r '(.client_payload.issue // empty), (.client_payload.issues // [])[]' \
                "$GITHUB_EVENT_PATH")
        fi
        ;;
    esac
fi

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
args+=(${event_args[@]+"${event_args[@]}"})
dry=false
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
