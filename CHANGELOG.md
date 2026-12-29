# Changelog

`@v1` follows the latest 1.x release.

## 1.3.0 (2026-12-29)

- Exit 3 of git-native-issuez 0.10 and later (only items a forge refused
  failed; the rest landed, and the next run sends them again) is a
  warning, as exit 75 is, and its problems are `::warning::` annotations;
  `fail-on-refused: true` fails the step instead. Before, exit 3 failed the
  step like 1. The summary says so.

## 1.2.0 (2026-12-21)

- Mode `issue` on an `issues` or `issue_comment` event hands git-issue the
  event (`git issue sync --event`, git-native-issuez 0.9.1 and later): a
  run the mirror's own write started, or one an earlier run already took
  in, ends without a request to any forge, and the summary says so. With
  an older git-issue the run is as before.

## 1.1.2 (2026-12-03)

- Works with git-native-issuez 0.7.0: it trusts the mirrors with
  `git issue mirror trust --all`. 0.7.0 refuses `trust` without names
  outside a terminal, so every run with `version: latest` failed with
  "name the mirrors, or --all for every one .gitissuez names".
- On Forgejo and Gitea runners the job's token also goes to
  `FORGEJO_TOKEN` (with `FORGEJO_INSTANCE_URL`): git-native-issuez reads
  `GITEA_TOKEN` for Gitea only, so a mirror on the Forgejo instance the
  workflow runs on had no token without `tokens`.

## 1.1.1 (2026-12-02)

- On the GitHub Marketplace. The README has a quick start and a section
  on versions; `action.yml`'s description says what it does. The code is
  the same as 1.1.0.

## 1.1.0 (2026-12-02)

- The job summary lists what went wrong in one *Problems* list (held
  deletes, failed issues, forges that stopped), and each is an
  `::error::` annotation too.
- `fail-on-retry` must be `true` or `false`, like `dry-run` and
  `confirm`; anything else fails the step.
- Every `pull_request*` event is refused, not only the four named
  before.
- A result `git issue sync` printed that isn't JSON goes to the summary
  as it came, and the step still ends on its exit status.
- A release extracts next to its directory and moves in once checked:
  a run cut short leaves no half-installed `git-issue` for the next one
  on a runner that keeps its tool cache.
- Spotting a pull request's `issue_comment` needs no `jq`.

## 1.0.0 (2026-12-02)

- Installs git-native-issuez (a release, checked against its
  `SHA256SUMS`, from GitHub or its copy on Codeberg; or `HEAD` built
  with Zig, cached by commit) and runs `git issue sync --json`.
- Modes `incremental`, `full` and `issue`; `dry-run`, `confirm`,
  `skip-actor`, `fail-on-retry`; outputs `mode`, `exit-code`, `changed`,
  `result`, `version`.
- Tokens per mirror, the job's token for the forge the workflow runs on;
  pull request events refused; a job summary of what came in and went
  out.
