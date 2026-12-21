Keep a repository's issues the same on GitHub, Codeberg, Forgejo and Gitea, from GitHub Actions or Forgejo Actions, with [git-native-issuez](https://github.com/EuroZig/git-native-issuez).

```yaml
- uses: EuroZig/issuez-sync@v1
  with:
    mode: ${{ github.event.issue && 'issue' || 'incremental' }}
    issue: ${{ github.event.issue.html_url }}
    tokens: |
      codeberg: ${{ secrets.CODEBERG_TOKEN }}
```

See the [quick start](https://github.com/EuroZig/issuez-sync#quick-start), and [git-native-issuez's own workflow](https://github.com/EuroZig/git-native-issuez/blob/main/.github/workflows/issuez.yml) for every input and output.

