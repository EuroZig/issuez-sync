# issuez-sync

[![test](https://github.com/EuroZig/issuez-sync/actions/workflows/test.yml/badge.svg)](https://github.com/EuroZig/issuez-sync/actions/workflows/test.yml)

Keep a repository's issues the same on GitHub, Codeberg, Forgejo and
Gitea, from a GitHub Actions or Forgejo Actions workflow. The issues live
in the repository's git (`refs/issues/*`) with
[git-native-issuez](https://github.com/EuroZig/git-native-issuez); this
action installs it and runs `git issue sync`, set up the way a CI run
needs it: an issue's event mirrors that issue within a minute, a
schedule catches the rest.

## Quick start

1. Name the forges in a `.gitissuez` at the repository's root:

   ```ini
   [mirrors]
   	primary = codeberg
   [mirror "github"]
   	url = github:acme/app
   [mirror "codeberg"]
   	url = forgejo:acme/app
   ```

2. Add a token for each forge other than the one the workflow runs on,
   as a secret (`CODEBERG_TOKEN`; see [Tokens](#tokens)). GitHub's is the
   job's own.

3. Add `.github/workflows/issuez.yml`:

   ```yaml
   name: issuez
   on:
     issues:
       types: [opened, edited, deleted, transferred, closed, reopened, labeled, unlabeled,
               assigned, unassigned, milestoned, demilestoned, locked, unlocked]
     issue_comment:
     schedule:
       - cron: "17 * * * *"
     workflow_dispatch:

   permissions:
     contents: write                # refs/issues/* and the mirror states
     issues: write                  # the GitHub mirror

   concurrency:
     group: issuez-sync
     cancel-in-progress: false

   jobs:
     mirror:
       runs-on: ubuntu-latest
       steps:
         - uses: actions/checkout@v7
         - uses: EuroZig/issuez-sync@v1
           with:
             mode: ${{ github.event.issue && 'issue' || 'incremental' }}
             issue: ${{ github.event.issue.html_url }}
             tokens: |
               codeberg: ${{ secrets.CODEBERG_TOKEN }}
   ```

   An issue's event mirrors that issue; the hourly run and a run by hand
   what changed since the last run. Start with a run by hand and
   `dry-run: true` to see what would change.

The workflow below adds a daily full run, a run by hand with its own
inputs, and the other forges' events.

## A complete workflow

`.github/workflows/issuez.yml`, one step per kind of run:

```yaml
name: issuez
on:
  issues:                          # what the mirror carries, not pins or types
    types: [opened, edited, deleted, transferred, closed, reopened, labeled, unlabeled,
            assigned, unassigned, milestoned, demilestoned, locked, unlocked]
  issue_comment:
  repository_dispatch:             # another forge's issue events (see below)
    types: [issuez-sync]
  schedule:
    - cron: "17 * * * *"           # hourly
    - cron: "41 3 * * *"           # daily
  workflow_dispatch:
    inputs:
      mode:
        type: choice
        options: [incremental, full, issue]
        default: incremental
      issue:
        description: "Mode issue: its URL, <mirror>#<n> or #n"
      dry-run:
        type: boolean
        description: "Show what would change, change nothing"
      confirm:
        type: boolean
        description: "Let through deletes mirrors.maxDeletes held"

permissions:
  contents: write                  # push refs/issues/* and the mirror states
  issues: write                    # the GitHub mirror, with the job's token

concurrency:
  group: issuez-sync               # one run at a time: each pulls and pushes
  cancel-in-progress: false

jobs:
  mirror:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v7

      - name: The event's issue
        if: >-
          github.event_name == 'issues' ||
          (github.event_name == 'issue_comment' && !github.event.issue.pull_request)
        uses: EuroZig/issuez-sync@v1
        with:
          mode: issue
          issue: ${{ github.event.issue.html_url }}
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}

      - name: Another forge's issue
        if: github.event_name == 'repository_dispatch'
        uses: EuroZig/issuez-sync@v1
        with:
          mode: issue
          issue: ${{ github.event.client_payload.issue }}
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}

      - name: Hourly, what changed
        if: github.event.schedule == '17 * * * *'
        uses: EuroZig/issuez-sync@v1
        with:
          mode: incremental
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}

      - name: Daily, every issue
        if: github.event.schedule == '41 3 * * *'
        uses: EuroZig/issuez-sync@v1
        with:
          mode: full
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}

      - name: By hand
        if: github.event_name == 'workflow_dispatch'
        uses: EuroZig/issuez-sync@v1
        with:
          mode: ${{ inputs.mode }}
          issue: ${{ inputs.issue }}
          dry-run: ${{ inputs.dry-run }}
          confirm: ${{ inputs.confirm }}
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}
```

Each run takes one step. The values in `with` reach the action as
inputs, not as shell text, so an issue's URL can't run anything.

With the `.gitissuez` from the [quick start](#quick-start), an `issues` or `issue_comment` event mirrors its issue within a minute:
only that one is read and sent on (`git issue sync --issue <its URL>`),
not every issue on every forge. The mirror's own writes with the job's
token start no workflow, so it can't loop. The other forges' events come
in as a `repository_dispatch` ([Fully event driven](#fully-event-driven)).

One change on GitHub can be several events: an issue opened with three
labels and an assignee sends `opened`, `assigned` and `labeled` three
times within seconds, and each starts a run. The `concurrency` group
keeps that to two: the first runs, each newer one takes the waiting
one's place (the replaced ones show as cancelled, without having run),
and the last one waiting runs after it. Each reads the issue as it is
then, so the first has usually seen everything and the second finds
nothing to do.

For Forgejo Actions, use the full URL, of GitHub or of the copy on
Codeberg (the same main and tags, pushed on every change):

```yaml
      - uses: https://codeberg.org/EuroZig/issuez-sync@v1
```

The release builds the action installs are on Codeberg too: each
git-native-issuez release copies its minimal builds and SHA256SUMS to
this repository's releases there (`git-native-issuez-v<version>`, binaries
only). The action tries GitHub first, then Codeberg, so a run goes on
while GitHub is down. `HEAD` builds from GitHub only.

## Modes

| `mode` | Runs | For |
|---|---|---|
| `incremental` | `git issue sync`: what changed on each forge since the last run, and every issue once a day | a schedule, the safety net |
| `full` | `git issue sync --full`: every issue on every forge | a daily or weekly run: deletes, transfers and reactions don't move an issue's update time |
| `issue` | `git issue sync --issue <each>`: the issues in `issue` only, read by number | an issue's event, a webhook, a run by hand |

`mode` has no default: each step says what it runs. In mode `issue`, an
`issue_comment` on a pull request mirrors nothing.

## Inputs

| Input | Default | |
|---|---|---|
| `version` | `latest` | `latest` (the latest release), a release (`0.6.0`), or `HEAD` (built from main) |
| `ref` | `main` | with `version: HEAD`, the branch to build, e.g. a pull request's |
| `tokens` | | one `<mirror>: <token>` per line, by the mirror's name in `.gitissuez` |
| `token` | the job's token | for mirrors on the forge the workflow runs on that `tokens` leaves out |
| `mode` | (required) | `incremental`, `full` or `issue` ([Modes](#modes)) |
| `issue` | | mode `issue`: the issues (space or line separated), each a URL on a mirror's forge, `<mirror>#<n>`, or one here (ID prefix, `#n`) |
| `dry-run` | `false` | show what would change, change nothing |
| `confirm` | `false` | let through deletes `mirrors.maxDeletes` held |
| `command` | `sync` | `none` only installs `git-issue` on `PATH`, for steps of your own |
| `args` | | more options for `git issue sync`: `--dry-run`, `--max-writes 100`, `--confirm` |
| `skip-actor` | | a dedicated mirror account's login: runs its own writes start end at once |
| `fail-on-retry` | `false` | fail on exit 75 instead of a warning |
| `fail-on-refused` | `false` | fail on exit 3 (only items a forge refused) instead of a warning |
| `working-directory` | `.` | the checked-out repository |
| `git-user-name`, `git-user-email` | github-actions[bot] | who issues are written as, when the repository has no git identity |

## Outputs

| Output | |
|---|---|
| `version` | the installed `git-issue` version |
| `mode` | what the run did: `incremental`, `full`, `issue`, or `none` (nothing to mirror) |
| `exit-code` | `git issue sync`'s exit status |
| `changed` | `true` when the run changed something here or on a forge |
| `result` | `git issue sync --json`'s result |

The job summary shows what came in from each forge, what went out to it
and what failed.

## What it does

1. Installs `git-issue`: a release's CLI-only (minimal) build, checked
   against the release's `SHA256SUMS`, from GitHub or else its copy on
   Codeberg; or
   for `HEAD`, main built with Zig, cached by commit.
2. Refuses pull request events. A mirror runs only once trusted, and
   trusting takes the URLs `.gitissuez` names: a pull request's
   `.gitissuez` could point a mirror at another repository, and the job's
   token would write there.
3. Gives each token in `tokens` a variable of its own, masked, and points
   the mirror's `issue.mirror.<name>.tokenEnv` at it. The job's token goes
   to the forge the workflow runs on: `GH_TOKEN` on GitHub; on Forgejo
   and Gitea, `FORGEJO_TOKEN` and `GITEA_TOKEN` for that instance
   (`FORGEJO_INSTANCE_URL`, `GITEA_INSTANCE_URL`).
4. Sets a git identity when the repository has none: the mirror writes
   commits.
5. Runs the mode given ([Modes](#modes)); a run `skip-actor` started
   ends at once, and so does mode `issue` for a pull request's comment.
6. Runs `git issue mirror trust` and `git issue sync --json`, which
   merges from the git remote (`origin`) first and pushes to it last:
   `refs/issues/*` and the mirror states, so each run goes on from the
   last. In mode `issue` on an `issues` or `issue_comment` event it adds
   `--event "$GITHUB_EVENT_PATH"` (git-native-issuez 0.9.1 and later): when
   the mirror state saw that issue as late as the event shows it, nothing
   of it is read from any forge.
7. Exit 75 (a rate limit, the write budget, another run going) is a
   warning: the next run goes on. So is exit 3 (git-native-issuez 0.10
   and later): only items a forge refused failed, such as a blocker or
   sub-issue over GitHub's limits, a reaction the instance doesn't allow,
   or a close Forgejo holds while its dependencies are open; the rest
   landed, and the next run sends them again. Exit 1 and 2 fail the step.

## Fully event driven

Each forge's issue events start a run for that issue:

- **GitHub**: `issues` and `issue_comment`, above.
- **Codeberg, another Forgejo or Gitea**: a workflow there sends GitHub a
  `repository_dispatch` with the issue's URL in `client_payload.issue`,
  which the workflow's "Another forge's issue" step mirrors (mode
  `issue`). In the Codeberg repository,
  `.forgejo/workflows/issuez-dispatch.yml`:

  ```yaml
  on:
    issues:
    issue_comment:
  jobs:
    dispatch:
      if: github.event.issue.pull_request == null
      runs-on: codeberg-tiny   # Codeberg's hosted runners, where enabled; any runner does
      steps:
        - env:
            TOKEN: ${{ secrets.ISSUEZ_DISPATCH_TOKEN }}
            ISSUE: ${{ github.event.issue.html_url }}
          run: |
            curl -fsS -X POST https://api.github.com/repos/acme/app/dispatches \
              -H "Authorization: Bearer $TOKEN" \
              -H "Accept: application/vnd.github+json" \
              -d "{\"event_type\":\"issuez-sync\",\"client_payload\":{\"issue\":\"$ISSUE\"}}"
  ```

  `ISSUEZ_DISPATCH_TOKEN` (Forgejo refuses secret names starting with
  `GITHUB_`): a fine-grained GitHub token for that one
  repository with *Contents: read and write* (what `repository_dispatch`
  takes). The mirror's own writes on Codeberg start this workflow too:
  the run they cause finds nothing to do and writes nothing, so it ends
  there. With a dedicated mirror account, skip them with
  `github.actor != '<the account>'` in the `if`.
- **Pushes of `refs/issues/*`** (`git issue sync`, `git issue` on a
  clone): GitHub starts no workflow for a push outside branches and tags
  (tested: a push to `refs/issues/...` ran nothing, the same commit on a
  branch ran), so these wait for the schedule. Keep it, hourly is plenty:
  it also catches an event whose run was replaced in the `concurrency`
  queue or failed.

A scheduled run is cheap: it lists only the issues updated on each forge
since the last run (one page each when little changed), and every issue
once a day, for what doesn't move an issue's update time there (deletes,
transfers, reactions). A daily `full` run puts that full listing at an
hour of your choosing; the hourly runs still do it when
that run was skipped (a run waiting in the `concurrency` group is
replaced by a newer one).

## By hand

**Run workflow** takes the "By hand" step: `mode` and `issue` as above;
`dry-run` shows in the job summary what would come in and go out, per
forge; `confirm` lets through the deletes `mirrors.maxDeletes` held (the
run that held them failed with exit 2). Do a dry run first on a new
setup.

## Tokens

The mirror writes as a bot, never as a person: every copy on a forge
shows as written by the token's account, so a person's token would make
everyone's issues and comments look like theirs there, fill their
notifications, and stop working when they leave. People post as
themselves from their own clones (`git issue sync`); in CI nothing is.

- **GitHub**, with the workflow on GitHub: the job's token, with
  `issues: write`. Its writes show as github-actions[bot], need no secret
  and start no workflow, so nothing loops.
- **Codeberg or another Forgejo/Gitea**: a dedicated account
  (`acme-mirror`) with a token limited to the repository (issues and
  repository write), as a secret. Such a token can't say which account it
  is: the mirror learns it from its first write, nothing to set. Its
  writes there start that forge's workflows: skip them in the dispatch
  workflow's `if` (`github.actor != 'acme-mirror'`).
- **The git remote**: `actions/checkout` leaves the job's token for
  `origin`, so pushing needs `contents: write`.

A person's own token works too, for trying it out.

## Notes

- Use a `concurrency` group: two runs at once would both pull and push.
  With events, a run waiting in the group is replaced by a newer one; the
  schedule catches an issue that was skipped that way.
- With a dedicated account's token for GitHub (not the job's), its writes
  start workflows too: `skip-actor: <the account>` ends those runs at
  once (`if: github.actor != '<the account>'` on the job saves the
  runner too). Without it, such a run asks no forge either: the mirror
  state shows the event's issue as the mirror wrote it (step 6).
- The first run of a big repository writes more than a forge takes at
  once (Codeberg: about 17 new issues in 5 minutes): it ends with 75 and
  the next runs go on. Run it by hand a few times, or schedule it more
  often until it caught up.
- In the workflow `CI` is set, so `git issue` there never posts as a
  person (`issue.sendAsMe`); people who push post their own as
  themselves from their clones, and the mirror links them.
- `HEAD` builds on every new commit of `ref` (a few minutes), cached by
  commit. GitHub lets only runs by collaborators save to the cache
  (`schedule`, `workflow_dispatch`, `repository_dispatch`): `issues` and
  `issue_comment` runs, which anyone can start, read it but can't save
  it, and build again while it is cold. After a new commit, a run by hand
  warms it. It needs `actions/cache` and `EuroZig/setup-zig` reachable,
  which a Forgejo runner without github.com actions may not have.
  Releases need neither: a release installs in seconds.
- Linux and macOS runners, x86_64 and aarch64.
- [docs/mirror.md](https://github.com/EuroZig/git-native-issuez/blob/main/docs/mirror.md)
  describes what a mirror run does.

## Versions

`@v1` moves to each 1.x release, which keeps inputs and outputs
compatible; `@v1.1.0` stays put, and a commit SHA too (what some
policies require). The [changelog](CHANGELOG.md) says what each changed.
The `version` input is separate: which git-native-issuez to install,
the latest release by default.

## License

MIT
