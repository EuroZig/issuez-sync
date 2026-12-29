#!/usr/bin/env bash
# git issue sync in the checked-out repository, set up as a CI run
# needs it: the tokens, trust, a git identity. Outputs: mode, exit-code,
# changed, result.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"
: "${INPUT_MODE?}" "${INPUT_ISSUE?}" "${INPUT_TOKENS?}" "${INPUT_TOKEN?}" "${INPUT_ARGS?}"
nothing() {
    echo "$1"
    out mode none
    out exit-code 0
    out changed false
    exit 0
}

# Trusting is what keeps a mirror pointing where the repository's owners
# said: a pull request's .gitissuez could point one at another repository,
# and the job's token would write there.
case "${GITHUB_EVENT_NAME:-}" in
pull_request*)
    die "issuez-sync doesn't run for pull requests (event $GITHUB_EVENT_NAME): use schedule, push or workflow_dispatch"
    ;;
esac
for b in "dry-run=$INPUT_DRY_RUN" "confirm=$INPUT_CONFIRM" "fail-on-retry=$INPUT_FAIL_ON_RETRY" \
    "fail-on-refused=${INPUT_FAIL_ON_REFUSED:-false}"; do
    [[ "$b" =~ =(true|false)$ ]] || die "${b%%=*} must be true or false, not ${b#*=}"
done

# The issues, each as `git issue sync --issue` takes it: a URL on a
# mirror's forge, <mirror>#<n>, or one here (an ID prefix, #n).
read -r -d '' -a issues <<<"$INPUT_ISSUE" || true
only=()
for i in ${issues[@]+"${issues[@]}"}; do
    [[ "$i" != -* ]] || die "issue: $i isn't an issue"
    only+=(--issue "$i")
done
case "$INPUT_MODE" in
issue)
    [ ${#only[@]} -gt 0 ] || die "mode issue: issue names none"
    what="issue: ${issues[*]}"
    ;;
full | incremental)
    [ ${#only[@]} -eq 0 ] || die "issue is set: it takes mode issue, not $INPUT_MODE"
    what="incremental: what changed on each forge since the last run"
    if [ "$INPUT_MODE" = full ]; then only=(--full) what="full: every issue on every forge"; fi
    ;;
'') die "mode is required: incremental, full or issue" ;;
*) die "mode must be incremental, full or issue, not $INPUT_MODE" ;;
esac

# A dedicated mirror account's writes start workflows: its own runs end here.
if [ -n "$INPUT_SKIP_ACTOR" ] && [ "${GITHUB_ACTOR:-}" = "$INPUT_SKIP_ACTOR" ]; then
    nothing "Started by $INPUT_SKIP_ACTOR, the mirror's own account: nothing to mirror"
fi
# issue_comment fires for pull requests too: nothing to mirror there.
if [ "$INPUT_MODE" = issue ] && [ "${GITHUB_EVENT_NAME:-}" = issue_comment ] &&
    grep -q '"pull_request" *: *{' "${GITHUB_EVENT_PATH:-/dev/null}" 2>/dev/null; then
    nothing "A pull request's comment: nothing to mirror"
fi

echo "Mode $what"
dry=$INPUT_DRY_RUN
read -ra args <<<"$INPUT_ARGS"
for a in ${args[@]+"${args[@]}"}; do [ "$a" != --dry-run ] || dry=true; done
if [ "$INPUT_DRY_RUN" = true ]; then only+=(--dry-run); fi
if [ "$INPUT_CONFIRM" = true ]; then only+=(--confirm); fi

git rev-parse --git-dir >/dev/null 2>&1 ||
    die "$PWD is not a git repository: check it out first (actions/checkout)"
[ -f .gitissuez ] || die "there is no .gitissuez in $PWD: it names the mirrors"
git config user.name >/dev/null || git config user.name "$INPUT_GIT_USER_NAME"
git config user.email >/dev/null || git config user.email "$INPUT_GIT_USER_EMAIL"

# The job's token, for mirrors on the forge the workflow runs on.
if [ -n "$INPUT_TOKEN" ]; then
    echo "::add-mask::$INPUT_TOKEN"
    if [ "${FORGEJO_ACTIONS:-}" = true ] || [ "${GITEA_ACTIONS:-}" = true ]; then
        # git-issue reads FORGEJO_TOKEN for Forgejo (Codeberg), GITEA_TOKEN
        # for Gitea, each for the instance its *_INSTANCE_URL names; a
        # Forgejo instance may be named either way in .gitissuez.
        export FORGEJO_TOKEN="${FORGEJO_TOKEN:-$INPUT_TOKEN}"
        export FORGEJO_INSTANCE_URL="${FORGEJO_INSTANCE_URL:-$GITHUB_SERVER_URL}"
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
    if [[ "$line" =~ ^[[:space:]]*(#|$) ]]; then continue; fi
    [[ "$line" == *:* ]] || die "tokens: one \"<mirror>: <token>\" per line"
    read -r name <<<"${line%%:*}" # read trims the spaces around
    read -r token <<<"${line#*:}"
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

# Every mirror .gitissuez names: without names, git-native-issuez 0.7.0
# asks on a terminal and refuses elsewhere.
git issue mirror trust --all
# The event's payload with its issue: a run the mirror's own write started,
# or one an earlier run took in, then ends without asking any forge. Only
# where git-issue knows --event (0.9.1 and later).
if [ "$INPUT_MODE" = issue ] && [ -f "${GITHUB_EVENT_PATH:-}" ] &&
    [[ "${GITHUB_EVENT_NAME:-}" =~ ^(issues|issue_comment)$ ]] &&
    grep -q -- '--event <file>' <<<"$(git issue sync --help 2>/dev/null)"; then
    only+=(--event "$GITHUB_EVENT_PATH")
fi
out mode "$INPUT_MODE"
result="$RUNNER_TEMP/issuez-sync-result.json"
code=0
git issue sync --json ${only[@]+"${only[@]}"} ${args[@]+"${args[@]}"} >"$result" || code=$?
out exit-code "$code"
eof="ISSUEZ_SYNC_EOF_$RANDOM$RANDOM"
printf 'result<<%s\n%s\n%s\n' "$eof" "$(cat "$result")" "$eof" >>"$GITHUB_OUTPUT"

summary=${GITHUB_STEP_SUMMARY:-/dev/null}
jq=(jq -r -f "$(dirname "$0")/result.jq" --arg code "$code" --arg dry "$dry" --arg issue "${issues[*]-}")
if ! [ -s "$result" ]; then
    :
elif command -v jq >/dev/null && jq -e 'type == "object"' "$result" >/dev/null 2>&1; then
    out changed "$("${jq[@]}" --arg out changed "$result")"
    # The summary, in the log too (where `gh run view --log` reads it), and
    # what went wrong as annotations.
    "${jq[@]}" --arg out summary "$result" | tee -a "$summary"
    # Exit 3: only what a forge refused failed, a warning each.
    level=error
    [ "$code" != 3 ] || level=warning
    "${jq[@]}" --arg out problems "$result" | sed "s/^/::$level::/"
else
    # shellcheck disable=SC2016 # backticks for Markdown
    printf '### issuez-sync\n\n```json\n%s\n```\n' "$(cat "$result")" >>"$summary"
fi

case "$code" in
0) ;;
75)
    msg="git issue sync stopped early (rate limit, write budget or another run); the next run goes on"
    if [ "$INPUT_FAIL_ON_RETRY" = true ]; then die "$msg"; fi
    echo "::warning::$msg"
    ;;
2) die "git issue sync: the setup (see above), or deletes held by mirrors.maxDeletes" ;;
3)
    msg="a forge refused some items (see above); the rest landed, and the next run sends them again"
    if [ "${INPUT_FAIL_ON_REFUSED:-false}" = true ]; then die "$msg"; fi
    echo "::warning::$msg"
    ;;
*) die "git issue sync failed (exit $code); what landed stays" ;;
esac
