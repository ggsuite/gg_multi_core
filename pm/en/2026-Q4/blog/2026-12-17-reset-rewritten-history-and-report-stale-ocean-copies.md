<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Reset rewritten history and report stale ocean copies

## Motivation

- `RepoFreshness` refused a checkout whose remote history was rewritten:
  after a force push the old commits look like unpushed commits, so the
  checkout counted as `unpushedCommits` and stayed on its old state for good
- `TicketLocalizer.addMissingBetween` refreshes the ocean copies of the
  repos between before it adds them. When that refresh failed, it returned
  an empty list without a word. The caller saw nothing missing, while the
  publish gate `throwWhenReposMissing` later refused the ticket

## Reset a rewritten history

- Before it reports `unpushedCommits`, `RepoFreshness` asks
  `git cherry <upstream> HEAD`
- When every commit ahead is marked `-`, the remote holds the same change
  under another hash: the history was rewritten, nothing is local work
- The old state is kept on `backup/<branch>-before-reset-<yyyymmdd-hhmmss>`
  (`RepoFreshness.backupBranchName`), then the checkout is reset to the
  upstream with `git reset --hard`
- The log says `Reset <label> to <upstream>: its history was rewritten on
  the remote. The old state stays on <backup>.`; a dry run says
  `Would reset …` and changes nothing
- A single commit of its own (`+`) still blocks as `unpushedCommits`

## Report a copy that cannot be refreshed

- `addMissingBetween` now logs `missingBetweenReport` and
  `staleOceanReport` when the refresh fails: which repos are missing and
  why their ocean copy stays as it is
- New parameter `strict`: it throws
  `The ticket lacks <repos>. The reports above name the cause and the
  command.` for every repo still missing, whether the refresh or the add
  failed. Without it nothing blocks, as before

## Tests

- Real git repositories: a force-pushed remote with an amended commit is
  reset and the backup branch points to the old head, a dry run changes
  nothing, an own commit on top still blocks
- `addMissingBetween`: the reports for a failing refresh, `strict` throws
  for a failing refresh and for a repo the add left out, and passes when
  every repo landed

## Open Points

- Backup branches stay in the checkout; nothing removes old ones
