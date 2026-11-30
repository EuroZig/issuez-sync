# issuez-sync

Keep a repository's issues and the forges its `.gitissuez` names the same,
from a GitHub Actions or Forgejo Actions workflow: installs
[git-native-issuez](https://github.com/EuroZig/git-native-issuez) and runs
`git issue mirror`, set up the way a CI run needs it.

## Usage

```yaml
name: issues
on:
  issues:
  issue_comment:
  schedule: [{ cron: "*/15 * * * *" }]
  workflow_dispatch:

permissions:
  contents: write   # push refs/issues/* and the mirror states
  issues: write     # the GitHub mirror, with the job's token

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
          tokens: |
            codeberg: ${{ secrets.CODEBERG_TOKEN }}
```

With a `.gitissuez` like:

```ini
[mirrors]
	primary = codeberg
[mirror "github"]
	url = github:acme/app
[mirror "codeberg"]
	url = forgejo:acme/app
```

An `issues` or `issue_comment` event mirrors its issue within a minute:
only that one is read and sent on (`git issue mirror --issue <its URL>`),
not every issue on every forge. The schedule catches what events don't
show: changes on the other forges, and changes pushed to the repository.
The mirror's own writes with the job's token start no workflow, so it
can't loop.

For Forgejo Actions, use the full URL:

```yaml
      - uses: https://github.com/EuroZig/issuez-sync@v1
```

## Inputs

| Input | Default | |
|---|---|---|
| `version` | `latest` | `latest` (the latest release), a release (`0.6.0`), or `HEAD` (built from main) |
| `tokens` | | one `<mirror>: <token>` per line, by the mirror's name in `.gitissuez` |
| `token` | the job's token | for mirrors on the forge the workflow runs on that `tokens` leaves out |
| `scope` | `auto` | `auto`: on `issues` and `issue_comment` events only the event's issue, else every issue; `all`: every issue |
| `command` | `mirror` | `none` only installs `git-issue` on `PATH`, for steps of your own |
| `args` | | more options for `git issue mirror`: `--dry-run`, `--max-writes 100`, `--confirm` |
| `fail-on-retry` | `false` | fail on exit 75 instead of a warning |
| `working-directory` | `.` | the checked-out repository |
| `git-user-name`, `git-user-email` | github-actions[bot] | who issues are written as, when the repository has no git identity |

## Outputs

| Output | |
|---|---|
| `version` | the installed `git-issue` version |
| `exit-code` | `git issue mirror`'s exit status |
| `changed` | `true` when the run changed something here or on a forge |
| `result` | `git issue mirror --json`'s result |

The job summary shows what came in from each forge, what went out to it
and what failed.

## What it does

1. Installs `git-issue`: a release's CLI-only (minimal) build, checked
   against the release's `SHA256SUMS`; or for `HEAD`, main built with
   Zig, cached by commit.
2. Refuses pull request events. A mirror runs only once trusted, and
   trusting takes the URLs `.gitissuez` names: a pull request's
   `.gitissuez` could point a mirror at another repository, and the job's
   token would write there.
3. Gives each token in `tokens` a variable of its own, masked, and points
   the mirror's `issue.mirror.<name>.tokenEnv` at it. The job's token goes
   to the forge the workflow runs on: `GH_TOKEN` on GitHub, `GITEA_TOKEN`
   for the instance on Forgejo and Gitea.
4. Sets a git identity when the repository has none: the mirror writes
   commits.
5. On an `issues` or `issue_comment` event, takes the event's issue (a
   pull request's comment has nothing to mirror: the step ends there).
6. Runs `git issue mirror trust` and `git issue mirror --json`, which
   syncs the git remote `git issue sync` uses (`origin`) before and after:
   `refs/issues/*` and the mirror states, so each run goes on from the
   last.
7. Exit 75 (a rate limit, the write budget, another run going) is a
   warning: the next run goes on. Exit 1 and 2 fail the step.

## Tokens

- **GitHub**, with the workflow on GitHub: the job's token works with
  `issues: write`; the mirror's writes show as github-actions[bot]. For a
  dedicated account, give its token: `github: ${{ secrets.MIRROR_GITHUB_TOKEN }}`.
- **Codeberg or another Forgejo/Gitea**: a token with issue and repository
  write access, as a secret.
- **The git remote**: `actions/checkout` leaves the job's token for
  `origin`, so pushing needs `contents: write`.

## Notes

- Use a `concurrency` group: two runs at once would both pull and push.
  With events, a run waiting in the group is replaced by a newer one; the
  schedule catches an issue that was skipped that way.
- With a dedicated account's token for GitHub (not the job's), its writes
  start workflows too: skip them with
  `if: github.actor != '<the account>'` on the job.
- `HEAD` builds on every new commit of main (about a minute); it needs
  `actions/cache` and `EuroZig/setup-zig` reachable, which a Forgejo
  runner without github.com actions may not have. Releases need neither.
- Linux and macOS runners, x86_64 and aarch64.
- [docs/mirror.md](https://github.com/EuroZig/git-native-issuez/blob/main/docs/mirror.md)
  describes what a mirror run does.

## License

MIT
