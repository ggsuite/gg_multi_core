// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_console_colors/gg_console_colors.dart';
import 'package:gg_git/gg_git.dart';
import 'package:gg_git/gg_git_test_helpers.dart';
import 'package:gg_log/gg_log.dart';
import 'package:gg_multi_core/src/backend/repo_freshness.dart';
import 'package:gg_process/gg_process.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as path;
import 'package:test/test.dart';

void main() {
  late Directory local;
  late Directory remote;
  late RepoFreshness repoFreshness;
  final messages = <String>[];
  void ggLog(String m) => messages.add(m);

  /// Runs git in [dir] and throws when it fails.
  Future<String> git(Directory dir, List<String> args) async {
    final result = await ggRunProcess('git', args, workingDirectory: dir.path);
    if (result.exitCode != 0) {
      throw Exception('git ${args.join(' ')}: ${result.stderr}');
    }
    return result.stdout.toString().trim();
  }

  /// A second checkout of [remote], used to publish commits the [local] one
  /// does not have yet.
  Future<Directory> cloneOfRemote() async {
    final dir = Directory.systemTemp.createTempSync('freshness_clone_');
    await ggRunProcess('git', ['clone', remote.path, dir.path]);
    return dir;
  }

  setUp(() async {
    messages.clear();
    (local, remote) = await initLocalAndRemoteGit();
    repoFreshness = RepoFreshness(ggLog: ggLog);

    await addAndCommitSampleFile(local);
    await pushLocalChangesUpstream(local, 'main');
  });

  tearDown(() {
    for (final dir in [local, remote]) {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    }
  });

  group('RepoBlocker', () {
    group('hints', () {
      test('name the cause and the commands for the folder', () {
        expect(RepoBlocker.unpushedCommits.hints('/ocean/org/repo'), [
          startsWith('Probably the history was rewritten on the remote'),
          'git -C /ocean/org/repo log --oneline "@{u}..HEAD"',
          'To drop them, keep them on a branch and reset to the remote:',
          'git -C /ocean/org/repo branch backup/before-reset',
          'git -C /ocean/org/repo reset --hard "@{u}"',
        ]);
        expect(RepoBlocker.uncommittedChanges.hints('r'), [
          startsWith('Probably an editor or a tool changed files'),
          'git -C r stash --include-untracked',
        ]);
        expect(RepoBlocker.stashedChanges.hints('r'), [
          startsWith('Look at the stashes'),
          'git -C r stash list',
          'git -C r stash clear',
        ]);
        expect(RepoBlocker.featureBranch.hints('r'), [
          startsWith('Probably work was started in this copy'),
          'git -C r checkout main',
        ]);
      });

      test('quote a folder with a space', () {
        expect(
          RepoBlocker.stashedChanges.hints(r'C:\Users\A B\repo')[1],
          r'git -C "C:\Users\A B\repo" stash list',
        );
      });

      test('are empty for what does not stop the run', () {
        expect(RepoBlocker.notAGitRepo.hints('r'), isEmpty);
        expect(RepoBlocker.noUpstream.hints('r'), isEmpty);
      });
    });
  });

  group('RepoFreshnessException', () {
    test('runs the commands on the label without a path', () {
      final report = rmConsoleColors(
        RepoFreshnessException({'org/repo': RepoBlocker.stashedChanges})
            .toString(),
      );
      expect(report, contains('    git -C org/repo stash list'));
    });
  });

  group('RepoFreshness', () {
    group('get', () {
      test('leaves a repository that is already up to date alone', () async {
        final head = await git(local, ['rev-parse', 'HEAD']);

        expect(await repoFreshness.get(ggLog: ggLog, directory: local), isNull);
        expect(await git(local, ['rev-parse', 'HEAD']), head);
      });

      test('fast-forwards a repository that is behind', () async {
        // Somebody else pushes — exactly the case an ocean checkout is in
        // after a rename landed on main.
        final other = await cloneOfRemote();
        await addAndCommitSampleFile(other, fileName: 'other.txt');
        await git(other, ['push']);
        final expected = await git(other, ['rev-parse', 'HEAD']);
        other.deleteSync(recursive: true);

        expect(await repoFreshness.get(ggLog: ggLog, directory: local), isNull);
        expect(await git(local, ['rev-parse', 'HEAD']), expected);
        expect(File(path.join(local.path, 'other.txt')).existsSync(), isTrue);
      });

      test('refreshes origin/HEAD from the remote after the fetch', () async {
        // The clone recorded main as the default; the server moved on.
        await git(local, ['remote', 'set-head', 'origin', 'main']);
        final other = await cloneOfRemote();
        await git(other, ['checkout', '-b', 'develop']);
        await git(other, ['push', '--set-upstream', 'origin', 'develop']);
        await git(remote, ['symbolic-ref', 'HEAD', 'refs/heads/develop']);
        other.deleteSync(recursive: true);

        expect(await repoFreshness.get(ggLog: ggLog, directory: local), isNull);
        expect(
          await git(local, ['symbolic-ref', 'refs/remotes/origin/HEAD']),
          'refs/remotes/origin/develop',
        );
      });

      test('retries a set-head the remote dropped', () async {
        // A checkout that never recorded origin/HEAD asks the remote for it
        // before it is classified.
        await git(local, ['remote', 'set-head', 'origin', '--delete']);

        final processWrapper = _DroppingSetHead();
        final result = await RepoFreshness(
          ggLog: ggLog,
          processWrapper: processWrapper,
          gitRetry: GitRetry.example,
        ).get(ggLog: ggLog, directory: local);

        expect(result, isNull);
        expect(processWrapper.setHeadCalls, 2);
        expect(
          await git(local, ['symbolic-ref', 'refs/remotes/origin/HEAD']),
          'refs/remotes/origin/main',
        );
      });

      test('reports a feature branch', () async {
        await createBranch(local, 'feature');

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.featureBranch,
        );
      });

      test('does not report the default branch as feature branch, '
          'even when it is not called main', () async {
        // The remote's default branch is develop, and local sits on it.
        await createBranch(local, 'develop');
        await git(local, ['push', '--set-upstream', 'origin', 'develop']);
        await git(remote, ['symbolic-ref', 'HEAD', 'refs/heads/develop']);
        await git(local, ['remote', 'set-head', 'origin', 'develop']);

        expect(await repoFreshness.get(ggLog: ggLog, directory: local), isNull);

        // main is a feature branch of that repository now.
        await git(local, ['checkout', 'main']);
        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.featureBranch,
        );
      });

      test('determines the default branch of a checkout whose origin/HEAD '
          'was never recorded, even when it is not main', () async {
        // The remote's default moves to develop.
        await git(local, ['push', 'origin', 'HEAD:refs/heads/develop']);
        await git(remote, ['symbolic-ref', 'HEAD', 'refs/heads/develop']);

        // Built the way an ocean copy is — `git init` + `remote add` +
        // `fetch` + `reset --hard`, never a real `git clone` — so
        // `origin/HEAD` was never recorded locally at all.
        final freshCopy = Directory.systemTemp.createTempSync(
          'freshness_fresh_',
        );
        addTearDown(() => freshCopy.deleteSync(recursive: true));
        await git(freshCopy, ['init', '-b', 'develop']);
        await git(freshCopy, ['remote', 'add', 'origin', remote.path]);
        await git(freshCopy, ['fetch', 'origin']);
        await git(freshCopy, ['reset', '--hard', 'origin/develop']);
        await git(freshCopy, ['branch', '--set-upstream-to', 'origin/develop']);

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: freshCopy),
          isNull,
        );
      });

      test('reports uncommitted changes', () async {
        await updateSampleFileWithoutCommitting(local);

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.uncommittedChanges,
        );
      });

      test('reports stashed changes', () async {
        await updateSampleFileWithoutCommitting(local);
        await git(local, ['stash']);

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.stashedChanges,
        );
      });

      test('reports unpushed commits', () async {
        await updateAndCommitSampleFile(local);

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.unpushedCommits,
        );
      });

      group('when the remote history was rewritten', () {
        /// Rewrites the last commit of the remote under a new hash and adds
        /// one on top — what a force push after a rebase leaves behind.
        Future<String> rewriteRemote() async {
          final other = await cloneOfRemote();
          await git(other, [
            'commit',
            '--amend',
            '--no-edit',
            '--date=2000-01-01T00:00:00',
          ]);
          await addAndCommitSampleFile(other, fileName: 'other.txt');
          await git(other, ['push', '--force']);
          final head = await git(other, ['rev-parse', 'HEAD']);
          other.deleteSync(recursive: true);
          return head;
        }

        test(
          'resets to the remote and keeps the old state on a branch',
          () async {
            final old = await git(local, ['rev-parse', 'HEAD']);
            final expected = await rewriteRemote();

            expect(
              await repoFreshness.get(ggLog: ggLog, directory: local),
              isNull,
            );
            expect(await git(local, ['rev-parse', 'HEAD']), expected);

            final backups = await git(local, [
              'branch',
              '--list',
              'backup/main-before-reset-*',
              '--format=%(refname:short)',
            ]);
            expect(backups.split('\n'), hasLength(1));
            expect(await git(local, ['rev-parse', backups]), old);
            expect(
              messages.map(rmConsoleColors).last,
              allOf(
                startsWith('Reset ${path.basename(local.path)} to '),
                contains('history was rewritten on the remote'),
                contains(backups),
              ),
            );
          },
        );

        test('a dry run only tells what it would do', () async {
          final old = await git(local, ['rev-parse', 'HEAD']);
          await rewriteRemote();
          await git(local, ['fetch']);

          expect(
            await repoFreshness.get(
              ggLog: ggLog,
              directory: local,
              dryRun: true,
              label: 'org/repo',
            ),
            isNull,
          );
          expect(await git(local, ['rev-parse', 'HEAD']), old);
          expect(await git(local, ['branch', '--list', 'backup/*']), isEmpty);
          expect(
            rmConsoleColors(messages.last),
            startsWith('Would reset org/repo to '),
          );
        });

        test('still reports a commit of its own', () async {
          await rewriteRemote();
          await addAndCommitSampleFile(local, fileName: 'mine.txt');

          expect(
            await repoFreshness.get(ggLog: ggLog, directory: local),
            RepoBlocker.unpushedCommits,
          );
          expect(await git(local, ['branch', '--list', 'backup/*']), isEmpty);
        });
      });

      test('names the backup branch after the branch and the time', () {
        expect(
          RepoFreshness.backupBranchName(
            'main',
            DateTime(2026, 12, 7, 9, 5, 3),
          ),
          'backup/main-before-reset-20261207-090503',
        );
      });

      test('reports a branch without an upstream', () async {
        await git(local, ['branch', '--unset-upstream']);

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: local),
          RepoBlocker.noUpstream,
        );
      });

      test('reports a folder that is no git repository', () async {
        final plain = Directory.systemTemp.createTempSync('freshness_plain_');
        addTearDown(() => plain.deleteSync(recursive: true));

        expect(
          await repoFreshness.get(ggLog: ggLog, directory: plain),
          RepoBlocker.notAGitRepo,
        );
      });

      test('throws when git fails', () async {
        final processWrapper = MockGgProcessWrapper();
        when(
          () => processWrapper.run(
            any(),
            any(),
            workingDirectory: any(named: 'workingDirectory'),
          ),
        ).thenAnswer((invocation) async {
          // The checkout is recognized, but everything after that fails.
          final args = invocation.positionalArguments[1] as List<String>;
          return args.first == 'rev-parse'
              ? ProcessResult(0, 0, '.git', '')
              : ProcessResult(0, 128, '', 'not a git repository');
        });

        late String message;
        try {
          await RepoFreshness(
            ggLog: ggLog,
            processWrapper: processWrapper,
            isFeatureBranch: _AlwaysFalse(ggLog: ggLog),
            isCommitted: _AlwaysTrue(ggLog: ggLog),
          ).get(ggLog: ggLog, directory: local);
        } catch (e) {
          message = e.toString();
        }

        expect(message, contains('Could not run "git stash list"'));
        expect(message, contains('not a git repository'));
      });
    });

    group('get with stashChanges', () {
      /// Publishes a commit [local] does not have yet and returns its hash.
      Future<String> pushFromElsewhere() async {
        final other = await cloneOfRemote();
        await addAndCommitSampleFile(other, fileName: 'other.txt');
        await git(other, ['push']);
        final head = await git(other, ['rev-parse', 'HEAD']);
        other.deleteSync(recursive: true);
        return head;
      }

      Future<RepoBlocker?> stashAndUpdate({bool dryRun = false}) =>
          repoFreshness.get(
            ggLog: ggLog,
            directory: local,
            stashChanges: true,
            dryRun: dryRun,
            label: 'org/repo',
          );

      test('stashes uncommitted and untracked changes, keeps the stash '
          'and updates', () async {
        final expected = await pushFromElsewhere();
        await updateSampleFileWithoutCommitting(local);
        File(path.join(local.path, 'untracked.txt')).writeAsStringSync('x');

        expect(await stashAndUpdate(), isNull);

        expect(await git(local, ['rev-parse', 'HEAD']), expected);
        expect(await git(local, ['status', '--porcelain']), isEmpty);
        expect(
          await git(local, ['stash', 'list']),
          contains(RepoFreshness.stashMessage),
        );
        expect(
          await git(local, ['show', '--name-only', '--format=', 'stash@{0}^3']),
          'untracked.txt',
        );
        expect(
          messages.map(rmConsoleColors),
          contains('Stashed the local changes of org/repo'),
        );
      });

      test('is not stopped by stashes that are already there', () async {
        final expected = await pushFromElsewhere();
        await updateSampleFileWithoutCommitting(local);
        await git(local, ['stash']);

        expect(await stashAndUpdate(), isNull);
        expect(await git(local, ['rev-parse', 'HEAD']), expected);
      });

      test('leaves a feature branch for the default branch and '
          'updates it', () async {
        final expected = await pushFromElsewhere();
        await createBranch(local, 'feature');
        await updateAndCommitSampleFile(local);
        final featureHead = await git(local, ['rev-parse', 'HEAD']);
        await updateSampleFileWithoutCommitting(local);

        expect(await stashAndUpdate(), isNull);

        expect(await git(local, ['rev-parse', '--abbrev-ref', 'HEAD']), 'main');
        expect(await git(local, ['rev-parse', 'HEAD']), expected);
        // The commits of the feature branch stay on it.
        expect(await git(local, ['rev-parse', 'feature']), featureHead);
        expect(
          messages.map(rmConsoleColors),
          containsAll([
            'Stashed the local changes of org/repo',
            'Switched org/repo from feature to main',
          ]),
        );
      });

      test('still reports commits the default branch has not pushed', () async {
        await updateAndCommitSampleFile(local);

        expect(await stashAndUpdate(), RepoBlocker.unpushedCommits);
      });

      test('reports the feature branch when the default branch cannot be '
          'checked out', () async {
        await createBranch(local, 'feature');

        final result = await RepoFreshness(
          ggLog: ggLog,
          defaultBranch: _FixedDefaultBranch(ggLog: ggLog),
        ).get(ggLog: ggLog, directory: local, stashChanges: true);

        expect(result, RepoBlocker.featureBranch);
        expect(
          await git(local, ['rev-parse', '--abbrev-ref', 'HEAD']),
          'feature',
        );
        expect(
          rmConsoleColors(messages.last),
          startsWith(
            'Could not switch ${path.basename(local.path)} to missing:',
          ),
        );
      });

      test('a dry run only tells what it would do', () async {
        await createBranch(local, 'feature');
        await updateSampleFileWithoutCommitting(local);
        final status = await git(local, ['status', '--porcelain']);

        expect(await stashAndUpdate(dryRun: true), isNull);

        expect(
          await git(local, ['rev-parse', '--abbrev-ref', 'HEAD']),
          'feature',
        );
        expect(await git(local, ['status', '--porcelain']), status);
        expect(await git(local, ['stash', 'list']), isEmpty);
        expect(
          messages.map(rmConsoleColors),
          containsAll([
            'Would stash the local changes of org/repo',
            'Would switch org/repo from feature to main',
          ]),
        );
      });
    });

    group('exec', () {
      test('reports that the repository is up to date', () async {
        await repoFreshness.exec(directory: local, ggLog: ggLog);
        expect(messages.last, 'up to date');
      });

      test('reports the blocker', () async {
        await updateSampleFileWithoutCommitting(local);
        await repoFreshness.exec(directory: local, ggLog: ggLog);
        expect(messages.last, 'has uncommitted changes');
      });
    });

    group('updateAll', () {
      test('updates every repository', () async {
        final other = await cloneOfRemote();
        addTearDown(() => other.deleteSync(recursive: true));

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local, other],
        );
      });

      test('tells which repositories are on the state of their remote '
          'now', () async {
        // One repository is brought up to date, one has nothing to update
        // from, one holds local work.
        final plain = Directory.systemTemp.createTempSync('freshness_plain_');
        addTearDown(() => plain.deleteSync(recursive: true));
        final dirty = await cloneOfRemote();
        addTearDown(() => dirty.deleteSync(recursive: true));
        await updateSampleFileWithoutCommitting(dirty);

        final upToDate = <String>[];
        await expectLater(
          repoFreshness.updateAll(
            ggLog: ggLog,
            directories: [local, plain, dirty],
            onUpToDate: (dir) => upToDate.add(dir.path),
          ),
          throwsA(isA<RepoFreshnessException>()),
        );

        expect(upToDate, [local.path]);
      });

      test('tells nothing in a dry run', () async {
        final upToDate = <String>[];
        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local],
          dryRun: true,
          onUpToDate: (dir) => upToDate.add(dir.path),
        );

        expect(upToDate, isEmpty);
      });

      test('makes the tags a copy of the remote tags with '
          'mirrorTags', () async {
        await git(local, ['tag', 'released']);
        await git(local, ['push', 'origin', 'released']);
        await git(local, ['tag', 'local-only']);

        // Without the option a tag only the checkout has stays.
        await repoFreshness.updateAll(ggLog: ggLog, directories: [local]);
        expect(await git(local, ['tag', '--list']), 'local-only\nreleased');

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local],
          mirrorTags: true,
        );
        expect(await git(local, ['tag', '--list']), 'released');
      });

      test('skips what has nothing to update from', () async {
        // A folder holding only a manifest, and one whose branch lost its
        // upstream: neither risks local work, so neither stops the run.
        final plain = Directory.systemTemp.createTempSync('freshness_plain_');
        addTearDown(() => plain.deleteSync(recursive: true));

        final detached = await cloneOfRemote();
        addTearDown(() => detached.deleteSync(recursive: true));
        await git(detached, ['branch', '--unset-upstream']);

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local, plain, detached],
        );
      });

      test('puts local work aside with stashChanges', () async {
        final other = await cloneOfRemote();
        addTearDown(() => other.deleteSync(recursive: true));
        await updateSampleFileWithoutCommitting(local);
        await createBranch(other, 'feature');

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local, other],
          workspacePath: local.parent.path,
          stashChanges: true,
        );

        expect(await git(local, ['status', '--porcelain']), isEmpty);
        expect(await git(other, ['rev-parse', '--abbrev-ref', 'HEAD']), 'main');
        expect(
          messages.map(rmConsoleColors),
          contains('Stashed the local changes of ${path.basename(local.path)}'),
        );
      });

      test('names every blocked repository at once', () async {
        final other = await cloneOfRemote();
        addTearDown(() => other.deleteSync(recursive: true));

        await updateSampleFileWithoutCommitting(local);
        await createBranch(other, 'feature');

        late RepoFreshnessException exception;
        try {
          await repoFreshness.updateAll(
            ggLog: ggLog,
            directories: [local, other],
          );
        } on RepoFreshnessException catch (e) {
          exception = e;
        }

        expect(exception.blocked, {
          path.basename(local.path): RepoBlocker.uncommittedChanges,
          path.basename(other.path): RepoBlocker.featureBranch,
        });
        expect(
          exception.toString(),
          contains('are not on the state of their remote'),
        );
        final report = rmConsoleColors(exception.toString());
        expect(report, contains('has uncommitted changes'));
        // Every repository gets the commands for its own folder.
        expect(
          report,
          contains('git -C ${local.absolute.path} stash --include-untracked'),
        );
        expect(report, contains('git -C ${other.absolute.path} checkout main'));
        expect(report, endsWith('Then run the command again.'));
      });

      test('a dry run reports the blockers instead of throwing', () async {
        await updateSampleFileWithoutCommitting(local);
        final head = await git(local, ['rev-parse', 'HEAD']);

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local],
          dryRun: true,
        );

        expect(
          messages.join('\n'),
          contains('are not on the state of their remote'),
        );
        expect(await git(local, ['rev-parse', 'HEAD']), head);
      });

      test('a dry run leaves a repository that is behind alone', () async {
        final other = await cloneOfRemote();
        addTearDown(() => other.deleteSync(recursive: true));
        await addAndCommitSampleFile(other, fileName: 'other.txt');
        await git(other, ['push']);

        final head = await git(local, ['rev-parse', 'HEAD']);

        await repoFreshness.updateAll(
          ggLog: ggLog,
          directories: [local],
          dryRun: true,
        );

        expect(await git(local, ['rev-parse', 'HEAD']), head);
      });

      test('labels the repositories relative to the workspace', () async {
        await updateSampleFileWithoutCommitting(local);

        late RepoFreshnessException exception;
        try {
          await repoFreshness.updateAll(
            ggLog: ggLog,
            directories: [local],
            workspacePath: local.parent.path,
          );
        } on RepoFreshnessException catch (e) {
          exception = e;
        }

        expect(exception.blocked.keys, [path.basename(local.path)]);
      });
    });
  });
}

/// A [DefaultBranch] that names a branch the repository does not have.
class _FixedDefaultBranch extends DefaultBranch {
  _FixedDefaultBranch({required super.ggLog});

  @override
  Future<String> get({
    required GgLog ggLog,
    required Directory directory,
  }) async => 'missing';
}

/// An [IsFeatureBranch] that never sees a feature branch.
class _AlwaysFalse extends IsFeatureBranch {
  _AlwaysFalse({required super.ggLog});

  @override
  Future<bool> get({
    required GgLog ggLog,
    required Directory directory,
  }) async => false;
}

/// An [IsCommitted] that always finds a clean working tree.
class _AlwaysTrue extends IsCommitted {
  _AlwaysTrue({required super.ggLog});

  @override
  Future<bool> get({
    required GgLog ggLog,
    required Directory directory,
  }) async => true;
}

/// Drops the first `git remote set-head` like a throttling remote does.
class _DroppingSetHead extends GgProcessWrapper {
  int setHeadCalls = 0;

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    Encoding? stdoutEncoding,
    Encoding? stderrEncoding,
  }) async {
    if (arguments.contains('set-head') && ++setHeadCalls == 1) {
      return ProcessResult(
        0,
        128,
        '',
        'Connection to github.com closed by remote host.',
      );
    }
    return super.run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
      stdoutEncoding: stdoutEncoding,
      stderrEncoding: stderrEncoding,
    );
  }
}
