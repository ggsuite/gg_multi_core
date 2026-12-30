# gg_multi_core

Workspace model of the gg_multi tool family - the ocean/tickets/trash
layout, organization folders, url parsing, git platforms, ticket
metadata and state.

`gg_multi` manages multi-package workspaces and orchestrates editing,
reviewing and publishing across all repos of a ticket. This package is
the foundation the other members of the family (`gg_multi_workspace`,
`gg_multi_commit`, `gg_multi_do_publish`) build on.

## What it provides

- **Workspace layout** (`workspace_utils.dart`, `constants.dart`,
  `ocean_migration.dart`, `trash.dart`): the three folders at a
  workspace root — `.ocean/` (all registered repos), `tickets/<id>/`
  (per-ticket clones) and `.trash/<id>/` (closed tickets, moved rather
  than deleted, and swept after 30 days) — plus `WorkspaceUtils.detectTicketPath()`, which finds the
  context from any working directory, and the automatic `.master` →
  `.ocean` rename for legacy workspaces.
- **Organization folders** (`repo_folder_resolver.dart`,
  `workspace_migration.dart`): the `<workspace>/<org>/<repo>` layout —
  destination, listing, resolving by name/manifest/remote url — and
  the migration that moves flat legacy workspaces into it.
- **Url parsing & git platforms** (`url_parser.dart`,
  `git_platform.dart`, `organization.dart`, `organization_utils.dart`,
  `repository.dart`): every GitHub and Azure DevOps url shape the
  platforms hand out, `fetchOrgRepos` via the `gh` / `az` CLIs, and
  the organization-selection prompt for ambiguous repo names.
- **Ticket metadata & state** (`ticket_json.dart`,
  `ticket_state.dart`, `ticket_cleanup.dart`): the local `ticket.json`
  (never committed), the ticket-level success cache in
  `<ticket>/.gg.json`, and `cleanUpTicket`, which deletes the remote
  feature branches and moves the whole ticket folder to the trash.
- **Commands in messages** (`ticket_command.dart`): `ticketCommand`
  appends `-i <ticket>` to a command a message names when gg runs
  outside the ticket folder, so it can be copied and run right there.
- **Ticket localization** (`ticket_localizer.dart`,
  `repo_dependencies.dart`, `graph_package_dirs.dart`):
  `TicketLocalizer` keeps the references between the repos of a ticket
  pointing at their checkouts. `check` reports the refs that are not
  localized and the ocean repos that lie between two ticket repos (over
  regular dependency edges, dev ones are ignored) but are missing in
  the ticket; `localizeUnlocalized` fixes the refs, installs the
  dependencies again (`installRepoDependencies`, Flutter aware; for
  many repos `installReposDependencies`: up to eight at a time where
  a repo resolves from the registry only, one at a time with a git
  dependency, without a lock file or with a `package.json`) and
  records only gg's own changes as `#gg:` commits — the user's work,
  including a hand-edited manifest, stays uncommitted. `outOfSync`
  names the repos with unlocalized refs and `repoDependenciesOutdated`
  the ones whose dependencies were never installed or whose resolution
  ignores a path override, so a caller resolves only those. Localizing
  resolves with `pub get`, never `pub upgrade`. A missing repo
  never blocks (the ocean can be stale): it is a warning with the hint
  `gg do add <repo>`. Only the publish gate (`throwWhenReposMissing`)
  stops on it. `graphPackageDirs` lists the folders of the
  ticket-shadowed dependency graph (ticket repos + unshadowed ocean).
- **Missing organization repos** (`missing_ocean_repos.dart`,
  `organization_repo_lists.dart`): `MissingOceanRepos` finds the repos
  of the registered organizations the ticket depends on (regular
  dependencies, followed through the ocean) that the ocean lacks. The
  organizations' repository lists decide, not the package registries,
  so a package that is not published yet is found as well. Without
  them in the ocean, the dependency graph cannot see a repo between the
  ticket repos that leads through them. Dependencies it cannot see — most
  likely private repositories the account has no access to — are reported
  too. Every report (`missing_repo_messages.dart`) names the probable
  cause and the command to run or try next.
- **Copying a repository** (`filesystem_utils.dart`): `copyDirectory`
  copies a directory tree. `skipNames` says what is left out: a plain
  name such as `node_modules` on every level, an entry with a `/` such
  as `.gg/publish_state.json` only at that place below the source. By
  default it leaves out `node_modules` and gg's own working files in
  the `.gg` folder of the copied directory, so a file a repository
  tracks under one of their names, e.g. `test/data/ticket.json`, is
  copied.
- **Freshness** (`repo_freshness.dart`): `RepoFreshness` fast-forwards a
  checkout to the remote branch it tracks; `updateAll` does it for many
  and names every checkout that holds local work at once. With
  `stashChanges` local work is put aside instead: changes are stashed
  and stay in the stash, a feature branch is left for the default
  branch; only unpushed commits on the default branch still block. A
  checkout whose remote history was rewritten — every commit ahead is
  on the remote under another hash — is reset to the remote, its old
  state kept on a `backup/<branch>-before-reset-<time>` branch.
  `RepoFreshnessException` names, below each blocked checkout, the
  probable cause and the `git -C <folder>` commands that resolve it
  (`RepoBlocker.hints`).
- **Git helpers** (`git_snapshot.dart`): `runGit` and
  `captureUncommitted`, shared by the push and publish flows.
- **Process running** (`process_runner.dart`): the family's single
  `ProcessRunner` typedef and `defaultProcessRunner` — one injectable
  process-runner type for every module and sub-package.
- **Publish skip check** (`publish_skip_check.dart`): decides whether
  a repo needs a release at all — dependency bumps outside the
  published constraint, or manual (non-`#gg:`) changes since the last
  release.
- **Settings** (`gg_rc.dart`): `GgRc`, the user's `~/.gg_rc` — flags
  preset per command path, written with every default when missing —
  and `ReadSettings`, the function type `GgRc.load` fits, for commands
  that take the reader injected so tests never touch the real file.

## License

`gg_multi_core` is licensed under the terms specified in the `LICENSE`
file.
