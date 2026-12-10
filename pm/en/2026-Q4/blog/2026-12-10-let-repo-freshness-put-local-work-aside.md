<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Let RepoFreshness put local work aside

## Motivation

- `RepoFreshness` brings a checkout to the state of the remote branch it
  tracks. So far it never touched a checkout that held local work:
  uncommitted changes, stashes, a feature branch or unpushed commits made
  it report a blocker, and `updateAll` threw for all of them at once
- That is right for a checkout someone works in. It is wrong for a
  checkout that only mirrors its remote: there a stray change, left by an
  editor or a tool, stops every update until someone cleans it up by hand
- A caller should be able to say: put the local work aside, keep it, and
  update anyway

## Strategy

- One opt-in switch, `stashChanges`, on `get` and `updateAll`
- Without it nothing changes: every blocker stays a blocker
- With it, only what cannot be put aside still blocks
- Nothing is discarded: changes go to the stash and stay there
- Every step is logged, so the user knows where the work went

## Stash the changes

- Uncommitted changes, untracked files included, are stashed with
  `git stash push --include-untracked`
- The stash carries the message `RepoFreshness.stashMessage`
  (`gg: stashed before updating to the remote`) and is not popped again:
  the checkout ends up exactly on the remote state, and the changes come
  back with `git stash pop`
- Stashes that are already there no longer block, otherwise the stash of
  one run would stop the next one

## Leave the feature branch

- A checkout on a feature branch is switched to the default branch, as
  gg_git's `DefaultBranch` names it, and then updated
- The commits of the feature branch stay on that branch
- When git refuses the checkout, the repository keeps its branch and is
  reported as `featureBranch`, with git's message in the log

## What still blocks

- Commits on the default branch the remote does not have
  (`unpushedCommits`): they cannot be stashed, and updating over them
  would need a decision only the user can make
- `notAGitRepo` and `noUpstream` are skipped as before

## Dry run

- A dry run logs `Would stash the local changes of <label>` and
  `Would switch <label> from <branch> to <default>` and changes nothing
- After a switch it returns null: the checkout is still on the feature
  branch, so the checks that follow would judge the wrong branch

## Logging

- `get` takes an optional `label`, by default the folder name;
  `updateAll` passes the path relative to the workspace, e.g.
  `ggsuite/gg_one`
- Stash and switch are logged as warnings, a failed switch as an error

## Tests

- Real git repositories with a bare remote: dirty and untracked changes
  are stashed and the checkout is fast-forwarded, existing stashes are
  ignored, a feature branch is left for main and keeps its commits,
  unpushed commits on main still block, a refused checkout reports the
  feature branch, and a dry run changes nothing
- `updateAll` hands the switch and the labels on

## Open Points

- Stashes created this way pile up when a checkout keeps getting dirty;
  nothing cleans them up
