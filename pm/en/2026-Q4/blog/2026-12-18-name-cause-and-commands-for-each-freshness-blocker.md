<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Name cause and commands for each freshness blocker

## Motivation

- `RepoFreshnessException` listed the blocked repositories and ended with
  `Commit, push or stash the changes, then run the command again.`
- For a checkout that only mirrors its remote that is the wrong advice,
  and for commits that are not pushed it gave no hint at all — typically
  a history rewritten on the remote

## Change

- `RepoBlocker.hints(dir)` gives the probable cause and the commands that
  resolve the state, for the checkout in `dir`:
  - uncommitted changes: `git -C <dir> stash --include-untracked`
  - stashes: `git -C <dir> stash list`, `git -C <dir> stash clear`
  - feature branch: `git -C <dir> checkout main`
  - unpushed commits: probably a rewritten history; look with
    `git -C <dir> log --oneline "@{u}..HEAD"`, drop with
    `git -C <dir> branch backup/before-reset` and
    `git -C <dir> reset --hard "@{u}"`
- Each command stands on a line of its own and `@{u}` is quoted, so it
  runs in bash, PowerShell and cmd alike; a folder with a space is quoted
- `updateAll` passes the absolute folder of each blocked repository
  (`RepoFreshnessException.paths`), so the commands run from anywhere

## Tests

- The hints of every blocker, the quoting, the report of `updateAll` with
  the commands for each folder, a label without a path
