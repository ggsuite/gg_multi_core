# Changelog

## Unreleased

### Changed

- Name the ticket in the commands of messages

Add ticketCommand: append -i <ticket> outside the ticket folder
Use it in the messages of TicketLocalizer and PublishPlanner

## 4.26.0 - 2026-12-18

### Changed

- Name cause and commands for each freshness blocker
- Describe RepoBlocker.hints in the README

## 4.25.0 - 2026-12-17

### Changed

- Reset rewritten history, report stale ocean copies
- Describe the reset of rewritten history

## 4.24.0 - 2026-12-10

### Changed

- Let RepoFreshness stash local work
- Describe RepoFreshness in the README

## 4.23.0 - 2026-12-06

### Added

- Add requireTicketPath that explains why a path lies in no ticket

## 4.22.0 - 2026-12-03

### Added

- Add the blog post of the change

### Changed

- Read git config values the way git writes them

## 4.21.0 - 2026-12-02

## 4.20.3 - 2026-12-02

### Changed

- Upgrade the SDK and the DNA and run migrate_doc_structure.dart
- Support git repositories without a manifest in tickets

## 4.20.2 - 2026-11-19

### Added

- Add the repos a breaking release strands

## 4.20.1 - 2026-11-15

### Changed

- Skip gg's working-copy files only where gg writes them

## 4.20.0 - 2026-11-14

### Added

- Add the blog post and describe the installs

### Changed

- Install, commit and refresh repos at the same time

## 4.19.0 - 2026-11-12

### Changed

- Re-export GgRc and ReadSettings from gg_one_core

## 4.18.0 - 2026-11-10

### Added

- Add the ReadSettings typedef that GgRc.load fits
- Add a blog post about the ReadSettings typedef
- Add the German blog post and list the settings in README

## 4.17.0 - 2026-11-06

### Changed

- Explain how to finish a ticket cleanup when another process still uses the ticket folder

## 4.16.0 - 2026-11-06

### Added

- Add TicketLocalizer.outOfSync and deprecate the upgrade option of localize: localizing resolves with pub get
- Add repoDependenciesOutdated: tells a repo whose dependencies were never installed or whose resolution ignores its path overrides

## 4.15.1 - 2026-11-06

### Changed

- Tighten dependencies

### Fixed

- Fix az CLI UTF-8 encoding, auto-generate ticket id/title/description, add only-PM-repo option, skip ticket cleanup prompt by default, stop auto-opening PR URLs

## 4.15.0 - 2026-10-30

### Added

- Add the ~/.gg_rc user settings and demand the repos between the ticket repos only above a breaking release

## 4.14.1 - 2026-10-30

### Changed

- Read the published constraint from the manifest first and fall back to the localize backup only for an old-style localized ref, so stale tracked backups no longer force a release

## 4.14.0 - 2026-10-29

### Changed

- Report the dependencies gg cannot see, and name the probable cause and the next step in every missing-repo message

## 4.13.0 - 2026-10-29

### Changed

- Make sure the organization repos a ticket depends on are in the ocean
- Fix the CHANGELOG spacing

## 4.12.0 - 2026-10-29

### Changed

- Edit commit messages, merge messages and version increments of all repos in one JSON file in VS Code

## 4.11.1 - 2026-10-23

### Changed

- Keep a .git inside repository names of SSH and org/repo targets

## 4.11.0 - 2026-10-19

### Changed

- Do not copy the create_repo state into tickets
- Check stdin and stdout before planning the questions
- Read ssh and git+ URLs and org names with capitals

## 4.10.1 - 2026-10-16

## 4.10.0 - 2026-10-14

### Added

- Add TicketLocalizer to keep the refs between ticket repos localized

## 4.9.4 - 2026-10-14

### Changed

- Drop the redundant »Not published.« from the publish skip line

## 4.9.3 - 2026-10-08

### Changed

- Never move a ticket into its own trash: closing a ticket from inside its folder (e.g. `gg do publish` with »Move to .trash«) copied it into a `.trash` below itself without end — it now moves to the `.trash` of the workspace root

## 4.9.2 - 2026-10-06

### Changed

- Merge main
- Upgrade_dependencies

## 4.9.1 - 2026-10-06

### Changed

- Upgrade dependencies

## 4.9.0 - 2026-10-05

### Changed

- `PublishSkipCheck` reads the history through the shared
`ContributedCommits` of gg_one_core, and a commit that touches nothing but
derived files (`CHANGELOG.md`, `.gg/`, lock files) no longer blocks the skip,
whatever its message says

## 4.8.0 - 2026-09-30

### Changed

- Retry the remaining git network commands: the remote branch deletion of cleanUpTicket and the origin/HEAD refresh of RepoFreshness run through gg_git's GitRetry

## 4.7.2 - 2026-09-30

### Changed

- Skip unchanged TypeScript packages on publish: read package.json ranges with npm semantics, fall back to the manifest when a backed-up spec carries no range

## 4.7.1 - 2026-09-23

## 4.7.0 - 2026-09-23

### Changed

- Expire trash entries and job directories after 30 days

## 4.6.2 - 2026-09-22

### Changed

- "Quiet

## 4.6.1 - 2026-09-15

### Fixed

- Wire the new helix --workspace mode into gg do init workspace, and fix a pre-existing RepoFreshness bug that misjudged a never-fetched checkout's non-main default branch as a feature branch

## 4.6.0 - 2026-09-14

### Added

- `WorkspaceUtils.isHiddenName` and `WorkspaceUtils.existingTicketDir`, which resolves a ticket name to a real ticket only — never to a hidden folder such as `.github` or a plain folder such as `doc`
- `WorkspaceUtils.ticketNameError`, `isValidTicketName` and `normalizeTicketName`: the one check for ticket names — a single folder name that is not empty, no path (no `/` or `\`, not absolute), not hidden and not `tickets` in any case — and the removal of one trailing separator (`T1/` from tab completion) and of one leading `tickets/` that leaves a valid name (`tickets/L1/` → `L1`); `existingTicketDir` returns `null` for every other name
- `WorkspaceUtils.newTicketDir`, the one place a ticket folder is created: it throws when the name is invalid, when the ticket exists, or when `<root>/<name>` or the legacy `<root>/tickets/<name>` is taken by something that is no ticket, takes an empty folder as it is and creates the folder non-recursively

### Fixed

- Hidden folders are never tickets: `WorkspaceUtils.isTicketDir` rejects `.github`, `.claude`, `.dart_tool` and every closed ticket in `.trash` (`<ticket>`, `<ticket> (2)`, …), even with a `ticket.json`; a ticket in a workspace root with a hidden name (`~/.ws/<ticket>`) stays a ticket
- `defaultOceanWorkspacePath`, `defaultGgMultiWorkspacePath` and `isInsideExistingWorkspace` walk past the `.trash` folder, so a command run in `<root>/.trash/…` resolves `<root>/.ocean` instead of `<root>/.trash/.ocean`, and a `.master` in the trash is no longer migrated as a workspace of its own
- `defaultOceanWorkspacePath` resolves `<root>/.ocean` from inside a legacy `<root>/tickets/<ticket>` that holds a `ticket.json` instead of `<root>/tickets/.ocean`, and climbs a relative `workingDir` such as `.` from its absolute path instead of stopping at `./.ocean`
- `.trash` and `tickets` are recognized in any case: a closed ticket in `.Trash/<ticket>` is no active ticket, `Tickets/<ticket>` is a legacy ticket — unless `Tickets` holds a `.ocean` or `.master` and is the workspace root itself
- `existingTicketDir` no longer resolves an empty or absolute name to the legacy `tickets` folder or to an arbitrary folder, because `path.join` drops the root in front of an absolute name

## 4.5.1 - 2026-09-11

### Fixed

- `gg do upgrade ocean` refreshes `origin/HEAD` after the fetch, so a default branch renamed on the server is picked up
- `gg do rm ticket` prints the `cd` hint for the workspace root of a flat `<root>/<ticket>` ticket instead of the folder above it
- Remove a stray `coverage:ignore-end` marker from `ticket_cleanup.dart` that broke `format_coverage --check-ignore` in dependent packages

## 4.5.0 - 2026-09-11

### Changed

- Build clone urls of Azure DevOps organizations in the SSH form git can open

## 4.4.0 - 2026-09-11

### Changed

- `PublishSkipCheck` resolves the declared default branch before falling back to `main`/`master`

### Fixed

- The ticket hash behind `did review`, `can review` and `did push` ignores the same files as `can commit` (`pubspec.lock`, `.gg/` state files), so an unchanged ticket is not reviewed twice

## 4.3.0 - 2026-09-10

### Changed

- Register the organization of Azure DevOps web URLs with their _git base path

### Fixed

- Rename the dna_base test fixtures to dna_dart

### Removed

- Remove the stray ticket.json from the repository root

## 4.2.0 - 2026-09-02

### Changed

- Install the dna_ggsuite DNA

## 4.1.2 - 2026-09-02

### Changed

- Use ggwsm in pipelines

### Fixed

- Fix Windows-specific test failures that blocked the review

## 4.1.1 - 2026-08-15

### Fixed

- Fix invalid refspec when deleting the ticket branch

## 4.1.0 - 2026-08-14

### Changed

- Rework copyright headers

### Fixed

- Cleanup copy right headers. Update to dart 3.13. Auto fixes.
- Cleanup copy right headers. Update to dart 3.13. Auto fixes. Setup quick-check pipeline.

## 4.0.0 - 2026-08-13

### Changed

- Report freshness blockers on a dry run and survive a repo without commits

## 3.1.1 - 2026-08-11

### Changed

- "First javascript implementation"
- Fix shell changes

## 3.1.0 - 2026-08-10

### Added

- `publish_config_io.dart`: `loadTicketRepoPublishFiles` layers the per-repo files over the legacy ticket-wide `gg-publish.json`

### Changed

- `PublishPlanner` keeps the answers per repository (`PublishPlan.configs` / `save()`) and asks every question again, with the recorded answer pre-selected
- `PublishPlanEntry` carries the pull-request body built from the recorded commits
- Refactor commit messages, version increment

## 3.0.1 - 2026-08-10

### Changed

- Make sure »dart pub upgrade --tighten --major-versions« is called before publishing

## 3.0.0 - 2026-08-10

## 2.3.1 - 2026-08-10

### Fixed

- Fix org-url repo add, code-workspace upkeep on rm and the auto-merge PR hint

## 2.3.0 - 2026-08-10

### Changed

- Don't review skipped packages
- Merge origin/main

## 2.2.1 - 2026-08-10

### Removed

- Merge .ticket with ticket.json. Remove usage of .ticket

## 2.2.0 - 2026-08-09

### Changed

- Improve commit behavior
- Move gg commit conventions from gg_git to gg_one_core
- Move the git and process plumbing to gg_git

## 2.1.0 - 2026-08-09

## 2.0.0 - 2026-08-08

### Fixed

- Fix azure URL bug

## 1.0.3 - 2026-08-07

### Fixed

- Fix issue with azure URLs

## 1.0.1 - 2026-08-05

### Changed

- Make pana work: 1.0.0 changelog headings, examples, shorter description

## 1.0.0 - 2026-08-05

### Added

- Initial boilerplate.

### Changed

- Split gg_multi into multiple packages
