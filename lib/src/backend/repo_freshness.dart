// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_args/gg_args.dart';
import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_git/gg_git.dart';
import 'package:gg_log/gg_log.dart';
import 'package:gg_one_core/gg_one_core.dart' as gg;
import 'package:path/path.dart' as path;

/// Why a repository was not brought to the state of its remote main branch.
///
/// Only some of these stop a run. A folder that carries **local work** must
/// not be updated behind the user's back and must not be reasoned about
/// either, so it ends the run and is named. A folder that simply has nothing
/// to update from carries no risk: it is reported and skipped.
enum RepoBlocker {
  /// The repository is checked out on a branch other than main or master.
  featureBranch('is on a feature branch'),

  /// The working tree carries changes that are not committed.
  uncommittedChanges('has uncommitted changes'),

  /// The repository holds stashes.
  stashedChanges('has stashed changes'),

  /// The current branch carries commits the remote does not have.
  unpushedCommits('has commits that are not pushed'),

  /// The folder holds a package but no git checkout.
  notAGitRepo('is no git repository', blocksTheRun: false),

  /// The current branch has no remote branch to be updated from.
  noUpstream('has no upstream branch', blocksTheRun: false);

  /// Constructor.
  const RepoBlocker(this.description, {this.blocksTheRun = true});

  /// What the blocker reads like in a report, e.g. `has uncommitted changes`.
  final String description;

  /// Whether a repository in this state ends the run instead of being
  /// skipped.
  final bool blocksTheRun;

  /// The probable cause of this state and the commands that resolve it for
  /// the checkout in [dir], one line each.
  ///
  /// The commands work in bash, PowerShell and cmd alike: each one stands
  /// on a line of its own, and `@{u}` is quoted, because PowerShell reads
  /// it as a hash table otherwise.
  List<String> hints(String dir) {
    final git = 'git -C ${_quoted(dir)}';
    return switch (this) {
      featureBranch => <String>[
        'Probably work was started in this copy. Move it to a ticket, '
            'then switch back:',
        '$git checkout main',
      ],
      uncommittedChanges => <String>[
        'Probably an editor or a tool changed files. Put them aside with:',
        '$git stash --include-untracked',
      ],
      stashedChanges => <String>[
        'Look at the stashes, then drop them once they are not needed:',
        '$git stash list',
        '$git stash clear',
      ],
      unpushedCommits => <String>[
        'Probably the history was rewritten on the remote (force push), or '
            'work was committed in this copy. Look at the commits:',
        '$git log --oneline "@{u}..HEAD"',
        'To drop them, keep them on a branch and reset to the remote:',
        '$git branch backup/before-reset',
        '$git reset --hard "@{u}"',
      ],
      notAGitRepo || noUpstream => const <String>[],
    };
  }

  static String _quoted(String dir) => dir.contains(' ') ? '"$dir"' : dir;
}

/// Thrown when repositories could not be brought to their remote state.
///
/// Every blocked repository is named at once: fixing them one exception at a
/// time would cost the user a full run per repository.
class RepoFreshnessException implements Exception {
  /// Constructor.
  RepoFreshnessException(this.blocked, {this.paths = const {}});

  /// The blocked repositories and the reason each one is blocked.
  final Map<String, RepoBlocker> blocked;

  /// The folder of each repository in [blocked], by its label; the
  /// commands of the report run on it. A label without one is used as is.
  final Map<String, String> paths;

  @override
  String toString() {
    final lines = <String>[
      cError(
        'The following repositories are not on the state of their '
        'remote:',
      ),
      for (final MapEntry(key: label, value: blocker) in blocked.entries) ...[
        cError('  $label ${blocker.description}'),
        for (final hint in blocker.hints(paths[label] ?? label))
          hint.startsWith('git ')
              ? '    ${cCmd(hint)}'
              : '    ${cDetail(hint)}',
      ],
      cAction('Then run the command again.'),
    ];
    return lines.join('\n');
  }
}

/// Brings a repository to the state of the remote branch it tracks.
///
/// A workspace resolves dependencies out of the manifests its repositories
/// carry, so a checkout that lags behind its remote makes gg reason about a
/// package that has since been renamed, split or removed. Updating first turns
/// every complaint that follows into a real one.
///
/// By default nothing is ever updated over local work: a repository that is
/// on a feature branch, dirty, stashed or ahead of its remote is reported as
/// blocked and left exactly as it is. With `stashChanges` the local work is
/// put aside instead, see [get].
class RepoFreshness extends GgGitBase<RepoBlocker?> {
  /// Constructor.
  RepoFreshness({
    required super.ggLog,
    super.processWrapper,
    Fetch? fetch,
    IsCommitted? isCommitted,
    IsFeatureBranch? isFeatureBranch,
    DefaultBranch? defaultBranch,
    this._gitRetry = const GitRetry(),
  }) : _fetch = fetch ?? Fetch(ggLog: ggLog),
       _defaultBranch = defaultBranch ?? DefaultBranch(ggLog: ggLog),
       _isCommitted = isCommitted ?? IsCommitted(ggLog: ggLog),
       _isFeatureBranch = isFeatureBranch ?? IsFeatureBranch(ggLog: ggLog),
       super(
         name: 'repo-freshness',
         description:
             'Fast-forwards a repository to the state of its remote branch.',
       );

  // ...........................................................................
  @override
  Future<RepoBlocker?> exec({
    required Directory directory,
    required GgLog ggLog,
    Map<String, dynamic> options = const {},
  }) async {
    final blocker = await get(directory: directory, ggLog: ggLog);
    ggLog(blocker == null ? 'up to date' : blocker.description);
    return blocker;
  }

  // ...........................................................................
  /// Fast-forwards [directory] to the branch it tracks.
  ///
  /// Returns null when the repository is on that state afterwards, or the
  /// reason it was left untouched.
  ///
  /// With [dryRun] nothing is fetched and nothing is merged; the repository is
  /// only classified. Every state that holds local work is decided locally, so
  /// a dry run reports exactly the repositories a real run would stop at.
  ///
  /// With [mirrorTags] the fetch also makes the tags of the checkout a copy
  /// of the remote's (gg_git's `Fetch`).
  ///
  /// With [stashChanges] local work no longer blocks the update: uncommitted
  /// changes, untracked files included, are stashed and stay in the stash, a
  /// feature branch is left for the default branch, and stashes already
  /// there are ignored. Commits the default branch has but its remote does
  /// not still block — they cannot be put aside. Each step is logged with
  /// [label], by default the folder name.
  @override
  Future<RepoBlocker?> get({
    required GgLog ggLog,
    required Directory directory,
    bool dryRun = false,
    bool mirrorTags = false,
    bool stashChanges = false,
    String? label,
  }) async {
    // A workspace folder counts as a repository as soon as it holds a
    // manifest, so it may well have no git checkout at all. git itself is
    // asked, not the presence of a `.git` folder: a folder that merely looks
    // like a checkout is no checkout.
    final gitDir = await processWrapper.run('git', [
      'rev-parse',
      '--git-dir',
    ], workingDirectory: directory.path);
    if (gitDir.exitCode != 0) {
      return RepoBlocker.notAGitRepo;
    }

    // A checkout that never recorded `origin/HEAD` at all — `git init` +
    // `remote add` + `fetch`, never a real `git clone` — has no cached
    // default to fall back on, so the feature-branch check below would
    // judge it against neither `main` nor `master` and misjudge a
    // repository whose real default is e.g. `develop`. Determine it now,
    // before classifying. A checkout that already has one keeps using it
    // for this run — it is only refreshed for the next, below — so a
    // default that changed on the server does not retroactively flag an
    // already-tracked branch as a feature branch mid-run.
    if (!dryRun) {
      final hasOriginHead = await processWrapper.run('git', [
        'symbolic-ref',
        'refs/remotes/origin/HEAD',
      ], workingDirectory: directory.path);
      if (hasOriginHead.exitCode != 0) {
        await _refreshOriginHead(directory);
      }
    }

    final onFeatureBranch = await _isFeatureBranch.get(
      ggLog: ggLog,
      directory: directory,
    );

    if (stashChanges) {
      label ??= path.basename(directory.path);
      if (!await _isCommitted.get(ggLog: ggLog, directory: directory)) {
        await _stash(directory, label: label, ggLog: ggLog, dryRun: dryRun);
      }
      if (onFeatureBranch) {
        final switched = await _switchToDefaultBranch(
          directory,
          label: label,
          ggLog: ggLog,
          dryRun: dryRun,
        );
        if (!switched) {
          return RepoBlocker.featureBranch;
        }
        // A dry run stays on the feature branch, so everything below would
        // judge the wrong branch.
        if (dryRun) {
          return null;
        }
      }
    } else {
      if (onFeatureBranch) {
        return RepoBlocker.featureBranch;
      }

      if (!await _isCommitted.get(ggLog: ggLog, directory: directory)) {
        return RepoBlocker.uncommittedChanges;
      }

      if ((await _git(directory, ['stash', 'list'])).isNotEmpty) {
        return RepoBlocker.stashedChanges;
      }
    }

    // One fetch brings the branches and the default branch the remote
    // declares now: left as the clone recorded it, a default branch renamed
    // on the server would pass as a feature branch on the next run.
    if (!dryRun) {
      await _fetch.get(
        ggLog: ggLog,
        directory: directory,
        refreshDefaultBranch: true,
        mirrorTags: mirrorTags,
      );
    }

    // Asked directly rather than through `UpstreamBranch`: a repository
    // without commits, or one whose remote branch is gone, fails this in ways
    // that command reports as an error. Here they all mean the same thing —
    // there is nothing to update from.
    final upstreamResult = await processWrapper.run('git', [
      'rev-parse',
      '--abbrev-ref',
      '--symbolic-full-name',
      '@{u}',
    ], workingDirectory: directory.path);

    final upstream = upstreamResult.stdout.toString().trim();
    if (upstreamResult.exitCode != 0 || upstream.isEmpty) {
      return RepoBlocker.noUpstream;
    }

    // »<upstream>...HEAD« counts both sides at once: what only the remote has
    // and what only the checkout has.
    final counts = await _git(directory, [
      'rev-list',
      '--left-right',
      '--count',
      '$upstream...HEAD',
    ]);
    final behindAhead = counts.split(RegExp(r'\s+'));
    final behind = int.parse(behindAhead.first);
    final ahead = int.parse(behindAhead.last);

    if (ahead > 0) {
      if (!await _onlyRewritten(directory, upstream)) {
        return RepoBlocker.unpushedCommits;
      }
      await _resetToRewritten(
        directory,
        upstream: upstream,
        label: label ?? path.basename(directory.path),
        ggLog: ggLog,
        dryRun: dryRun,
      );
      return null;
    }

    if (behind > 0 && !dryRun) {
      await waitUntilUnlocked(directory: directory, ggLog: ggLog);
      await _git(directory, ['merge', '--ff-only', upstream]);
    }

    return null;
  }

  // ...........................................................................
  /// Fast-forwards every repository in [directories], at most [maxParallel] at
  /// a time — by default as many as a remote takes at once — and throws a
  /// [RepoFreshnessException] naming each one that holds local work. A folder
  /// with nothing to update from is skipped silently.
  ///
  /// Paths are reported relative to [workspacePath] when it is given, so the
  /// report reads `ggdna/dna_dart` instead of an absolute path.
  ///
  /// With [dryRun] nothing is changed and nothing is thrown: the repositories
  /// that would stop a real run are logged instead, so a dry run does not
  /// promise a run that then aborts.
  ///
  /// [onUpToDate] is told every repository that is on the state of its
  /// remote afterwards — fetched and fast-forwarded, [mirrorTags] included —
  /// so a caller that needs that state next does not fetch it a second time.
  /// Never called in a dry run.
  ///
  /// With [stashChanges] local work is put aside instead of blocking, see
  /// [get].
  Future<void> updateAll({
    required GgLog ggLog,
    required Iterable<Directory> directories,
    String? workspacePath,
    int? maxParallel,
    bool dryRun = false,
    bool mirrorTags = false,
    bool stashChanges = false,
    void Function(Directory directory)? onUpToDate,
  }) async {
    maxParallel ??= gg.GgParallelism.network;
    final repos = directories.toList();
    final blockers = List<RepoBlocker?>.filled(repos.length, null);

    await _runWithLimit(repos.length, maxParallel, (index) async {
      blockers[index] = await get(
        ggLog: ggLog,
        directory: repos[index],
        dryRun: dryRun,
        mirrorTags: mirrorTags,
        stashChanges: stashChanges,
        label: _label(repos[index], workspacePath),
      );
      if (blockers[index] == null && !dryRun) {
        onUpToDate?.call(repos[index]);
      }
    });

    final blocked = <String, RepoBlocker>{};
    final paths = <String, String>{};
    for (var i = 0; i < repos.length; i++) {
      final blocker = blockers[i];
      if (blocker != null && blocker.blocksTheRun) {
        final label = _label(repos[i], workspacePath);
        blocked[label] = blocker;
        paths[label] = path.absolute(repos[i].path);
      }
    }

    if (blocked.isEmpty) {
      return;
    }

    if (dryRun) {
      ggLog(RepoFreshnessException(blocked, paths: paths).toString());
      return;
    }

    throw RepoFreshnessException(blocked, paths: paths);
  }

  // ######################
  // Private
  // ######################

  final Fetch _fetch;
  final IsCommitted _isCommitted;
  final IsFeatureBranch _isFeatureBranch;
  final DefaultBranch _defaultBranch;
  final GitRetry _gitRetry;

  // ...........................................................................
  /// Stashes the uncommitted changes of [directory], untracked files
  /// included. The stash stays: the changes are back with `git stash pop`.
  Future<void> _stash(
    Directory directory, {
    required String label,
    required GgLog ggLog,
    required bool dryRun,
  }) async {
    if (!dryRun) {
      await waitUntilUnlocked(directory: directory, ggLog: ggLog);
      await _git(directory, [
        'stash',
        'push',
        '--include-untracked',
        '--message',
        stashMessage,
      ]);
    }
    ggLog(
      cWarn('${dryRun ? 'Would stash' : 'Stashed'} the local changes of ') +
          cPath(label),
    );
  }

  /// The message of a stash [get] creates.
  static const stashMessage = 'gg: stashed before updating to the remote';

  // ...........................................................................
  /// Whether every commit of [directory] that [upstream] lacks is there under
  /// another hash — the remote history was rewritten, nothing is local work.
  /// `git cherry` marks such a commit with `-`, a commit of its own with `+`.
  Future<bool> _onlyRewritten(Directory directory, String upstream) async {
    final cherry = await _git(directory, ['cherry', upstream, 'HEAD']);
    final lines = cherry.split('\n').where((l) => l.trim().isNotEmpty);
    return lines.isNotEmpty && lines.every((l) => l.startsWith('-'));
  }

  // ...........................................................................
  /// Moves [directory] to [upstream], whose rewritten history holds every
  /// commit of the checkout already. The old state stays on a backup branch,
  /// named in the log.
  Future<void> _resetToRewritten(
    Directory directory, {
    required String upstream,
    required String label,
    required GgLog ggLog,
    required bool dryRun,
  }) async {
    final branch = await _git(directory, ['rev-parse', '--abbrev-ref', 'HEAD']);
    final backup = backupBranchName(branch, DateTime.now());
    if (!dryRun) {
      await waitUntilUnlocked(directory: directory, ggLog: ggLog);
      await _git(directory, ['branch', backup]);
      await _git(directory, ['reset', '--hard', upstream]);
    }
    ggLog(
      cWarn('${dryRun ? 'Would reset' : 'Reset'} ') +
          cPath(label) +
          cWarn(
            ' to $upstream: its history was rewritten on the remote. '
            'The old state ${dryRun ? 'would stay' : 'stays'} on $backup.',
          ),
    );
  }

  /// The branch that keeps the state of [branch] before a reset at [time],
  /// e.g. `backup/main-before-reset-20261217-143005`.
  static String backupBranchName(String branch, DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
    return 'backup/$branch-before-reset-$stamp';
  }

  // ...........................................................................
  /// Checks out the default branch of [directory]. Returns false when git
  /// refuses, e.g. because the branch exists neither locally nor on the
  /// remote; the repository then stays where it is.
  Future<bool> _switchToDefaultBranch(
    Directory directory, {
    required String label,
    required GgLog ggLog,
    required bool dryRun,
  }) async {
    final branch = await _git(directory, ['rev-parse', '--abbrev-ref', 'HEAD']);
    final defaultBranch = await _defaultBranch.get(
      ggLog: ggLog,
      directory: directory,
    );
    if (!dryRun) {
      await waitUntilUnlocked(directory: directory, ggLog: ggLog);
      final result = await processWrapper.run('git', [
        'checkout',
        defaultBranch,
      ], workingDirectory: directory.path);
      if (result.exitCode != 0) {
        ggLog(
          cError(
            'Could not switch $label to $defaultBranch: '
            '${result.stderr.toString().trim()}',
          ),
        );
        return false;
      }
    }
    ggLog(
      cWarn('${dryRun ? 'Would switch' : 'Switched'} ') +
          cPath(label) +
          cWarn(' from $branch to $defaultBranch'),
    );
    return true;
  }

  // ...........................................................................
  /// Asks the remote which branch it declares as its default, for a checkout
  /// that never recorded an `origin/HEAD`. It is not allowed to fail the
  /// update: a remote that cannot answer this leaves things as they are. A
  /// connection the remote drops is retried.
  Future<void> _refreshOriginHead(Directory directory) async {
    await _gitRetry.run(
      () => processWrapper.run('git', [
        'remote',
        'set-head',
        'origin',
        '--auto',
      ], workingDirectory: directory.path),
      ggLog: ggLog,
      description: 'git remote set-head origin --auto',
    );
  }

  // ...........................................................................
  /// Runs git with [args] in [directory] and returns its trimmed output.
  Future<String> _git(Directory directory, List<String> args) async {
    final result = await processWrapper.run(
      'git',
      args,
      workingDirectory: directory.path,
    );

    if (result.exitCode != 0) {
      throw Exception(
        cError(
          'Could not run "git ${args.join(' ')}" in '
          '"${path.basename(directory.path)}": '
          '${result.stderr.toString().trim()}',
        ),
      );
    }

    return result.stdout.toString().trim();
  }

  // ...........................................................................
  /// `<org>/<repo>` relative to [workspacePath], or the folder name.
  String _label(Directory directory, String? workspacePath) =>
      workspacePath == null
      ? path.basename(directory.path)
      : path.relative(directory.path, from: workspacePath);

  // ...........................................................................
  /// Runs [task] for every index below [count], [limit] of them at a time.
  Future<void> _runWithLimit(
    int count,
    int limit,
    Future<void> Function(int index) task,
  ) async {
    var next = 0;
    Future<void> worker() async {
      while (next < count) {
        await task(next++);
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < limit && i < count; i++) worker(),
    ]);
  }
}

/// Mocktail mock
class MockRepoFreshness extends MockDirCommand<RepoBlocker?>
    implements RepoFreshness {}
