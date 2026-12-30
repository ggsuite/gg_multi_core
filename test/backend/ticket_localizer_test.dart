// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';
import 'dart:io';

import 'package:gg_local_package_dependencies/gg_local_package_dependencies.dart';
import 'package:gg_localize_refs/gg_localize_refs.dart';
import 'package:gg_log/gg_log.dart';
import 'package:gg_multi_core/gg_multi_core.dart';
import 'package:gg_one_core/gg_one_core.dart' as gg;
import 'package:gg_process/gg_process.dart';
import 'package:gg_status_printer/gg_status_printer.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as path;
import 'package:test/test.dart';

class MockGitHubPlatform extends Mock implements GitHubPlatform {}

class MockRepoFreshness extends Mock implements RepoFreshness {}

/// Fails like a platform that cannot be reached at all.
class ThrowingMissingOceanRepos extends MissingOceanRepos {
  @override
  Future<MissingOceanReposReport> find({
    required String oceanPath,
    String? ticketPath,
    Iterable<Directory> roots = const <Directory>[],
  }) => throw Exception('boom');
}

void main() {
  late Directory tmp;
  late Directory ticket;
  late Directory ocean;
  late List<List<String>> installs;
  late Set<String> failingInstalls;
  late TicketLocalizer localizer;
  final messages = <String>[];
  void ggLog(String m) => messages.add(rmControls(m));

  // ...........................................................................
  /// Records the install commands instead of resolving against the registry;
  /// the repos in [failingInstalls] fail.
  Future<ProcessResult> fakeRunner(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool runInShell = false,
  }) async {
    final repo = path.basename(workingDirectory!);
    installs.add(<String>[repo, executable, ...arguments]);
    return failingInstalls.contains(repo)
        ? ProcessResult(0, 1, '', 'offline')
        : ProcessResult(0, 0, '', '');
  }

  // ...........................................................................
  /// Runs git in [dir] and returns its trimmed stdout.
  Future<String> git(Directory dir, List<String> args) async {
    final result = await ggRunProcess('git', args, workingDirectory: dir.path);
    if (result.exitCode != 0) {
      throw Exception('git ${args.join(' ')}: ${result.stderr}');
    }
    return result.stdout.toString().trim();
  }

  // ...........................................................................
  /// Writes [content] to [file] below [dir], creating its folders.
  void write(Directory dir, String file, String content) {
    File(path.join(dir.path, file))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  // ...........................................................................
  /// A Dart pubspec of [name] depending on [deps] and [devDeps].
  String pubspec(
    String name, [
    List<String> deps = const <String>[],
    List<String> devDeps = const <String>[],
  ]) {
    final buffer = StringBuffer()
      ..writeln('name: $name')
      ..writeln('version: 1.0.0')
      ..writeln('environment:')
      ..writeln('  sdk: ">=3.0.0 <4.0.0"');
    for (final (section, names) in [
      ('dependencies', deps),
      ('dev_dependencies', devDeps),
    ]) {
      if (names.isNotEmpty) {
        buffer.writeln('$section:');
        for (final dep in names) {
          buffer.writeln('  $dep: ^1.0.0');
        }
      }
    }
    return buffer.toString();
  }

  // ...........................................................................
  /// A ticket repo [name] with [files], committed on main and checked out on
  /// a feature branch, unless [onMain].
  Future<Directory> repo(
    String name,
    Map<String, String> files, {
    bool onMain = false,
  }) async {
    final dir = Directory(path.join(ticket.path, name))..createSync();
    files.forEach((file, content) => write(dir, file, content));
    // gg commits only with git's EOL conversion on.
    write(dir, '.gitattributes', '* text=auto eol=lf');
    await git(dir, ['init', '--initial-branch', 'main']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await git(dir, ['add', '.']);
    await git(dir, ['commit', '-m', 'Initial commit']);
    if (!onMain) {
      await git(dir, ['checkout', '-b', 'feat']);
    }
    return dir;
  }

  // ...........................................................................
  /// An ocean repo [name] depending on [deps] and [devDeps]; the ocean
  /// needs no git.
  void oceanRepo(
    String name, [
    List<String> deps = const <String>[],
    List<String> devDeps = const <String>[],
  ]) => write(
    Directory(path.join(ocean.path, 'org', name)),
    'pubspec.yaml',
    pubspec(name, deps, devDeps),
  );

  // ...........................................................................
  /// The ticket repos in dependency order, as gg sorts them.
  Future<List<Node>> nodes() =>
      SortedProcessingList(ggLog: ggLog).get(directory: ticket, ggLog: ggLog);

  // ...........................................................................
  /// The paths `git status` reports for [dir].
  Future<List<String>> status(Directory dir) async {
    final result = await ggRunProcess('git', [
      'status',
      '--porcelain',
      '-uall',
    ], workingDirectory: dir.path);
    return const LineSplitter()
        .convert(result.stdout.toString())
        .map((line) => line.substring(3))
        .toList();
  }

  // ...........................................................................
  /// The overrides file of [dir], or null.
  String? overridesOf(Directory dir) {
    final file = File(path.join(dir.path, 'pubspec_overrides.yaml'));
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  // ...........................................................................
  /// Whether the recorded `doCommit` state of [dir] matches its tree.
  Future<bool> committed(Directory dir) => gg.GgState(ggLog: ggLog)
      .readSuccess(directory: dir, key: gg.GgState.doCommitKey, ggLog: ggLog);

  // ...........................................................................
  /// Records the `doCommit` state of [dir], as `gg do commit` does.
  Future<void> recordCommitted(Directory dir) =>
      gg.GgState(ggLog: ggLog)
          .writeSuccess(directory: dir, key: gg.GgState.doCommitKey);

  // ...........................................................................
  /// The `publish_config.json` of a repo recording [increment], as
  /// `gg do review` answers it.
  Map<String, String> recorded(String increment) => {
    '.gg/publish_config.json':
        '{"publishConfig": {"versionIncrement": "$increment"}}',
  };

  /// The `publish_config.json` of a repo whose release breaks.
  final breakingRelease = recorded('major');

  // ...........................................................................
  /// A ticket {a, b, d}: a depends on b (not localized) and on the ocean's c,
  /// which depends on d — so c is missing between a and d, whose release
  /// with [increment] breaks.
  Future<Directory> ticketMissingC({String? increment = 'major'}) async {
    final a = await repo('a', {
      'pubspec.yaml': pubspec('a', ['b', 'c']),
    });
    await repo('b', {'pubspec.yaml': pubspec('b')});
    await repo('d', {
      'pubspec.yaml': pubspec('d'),
      if (increment != null) ...recorded(increment),
    });
    oceanRepo('c', ['d']);
    return a;
  }

  /// A second chain a2 -> c2 (ocean) -> d2, nothing recorded for d2.
  Future<void> ticketMissingC2() async {
    await repo('a2', {
      'pubspec.yaml': pubspec('a2', ['c2']),
    });
    await repo('d2', {'pubspec.yaml': pubspec('d2')});
    oceanRepo('c2', ['d2']);
  }

  /// The warning about [names] missing in the ticket below the release of d,
  /// as logged.
  List<String> missingWarning(List<String> names) => [
    for (final line in missingBetweenReport(names, breaking: ['d']))
      rmControls(line),
  ];

  setUp(() {
    messages.clear();
    installs = <List<String>>[];
    failingInstalls = <String>{};
    tmp = Directory.systemTemp.createTempSync('ticket_localizer_test_');
    ocean = Directory(path.join(tmp.path, '.ocean'));
    ticket = Directory(path.join(tmp.path, 'ticket'))..createSync();
    write(ticket, 'ticket.json', '{"description": "Ticket description"}');
    localizer = TicketLocalizer(ggLog: ggLog, processRunner: fakeRunner);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  group('TicketLocalizer', () {
    // .........................................................................
    group('check', () {
      test('reports the unlocalized refs by repo path', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.isInSync, isFalse);
        expect(result.unlocalized.keys, [a.path]);
        final ref = result.unlocalized[a.path]!.single;
        expect(ref.dependency, 'b');
        expect(ref.kind, UnlocalizedRefKind.missing);
        expect(result.missingRepos, isEmpty);
      });

      test('is in sync once the refs are localized', () async {
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        await localizer.localize(repos: await nodes(), ggLog: ggLog);

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );
        expect(result.isInSync, isTrue);
      });

      test('drops the notes of the graphs', () async {
        // A dev dependency closing a cycle is cut with a note.
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {
          'pubspec.yaml': pubspec('b', [], ['a']),
        });
        oceanRepo('x');
        final repos = await nodes();
        messages.clear();

        await localizer.check(ticketDir: ticket, repos: repos);

        expect(messages, isEmpty);
      });

      test('reports the ocean repos between the ticket repos', () async {
        await ticketMissingC();
        // Reached from a ticket repo, but not between two of them.
        oceanRepo('e');
        write(
          Directory(path.join(ticket.path, 'd')),
          'pubspec.yaml',
          pubspec('d', ['e']),
        );

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingRepos, ['c']);
        expect(result.breakingRepos, {'d'});
      });

      test('reports no repo between when no release breaks', () async {
        // c keeps its ^1.0.0 constraint: a minor release of d fits it.
        await ticketMissingC(increment: 'minor');

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingRepos, isEmpty);
        expect(result.breakingRepos, isEmpty);
      });

      test('follows no dev dependency edge', () async {
        // a -dev-> c -> d: a's tests resolve c, but pub never resolves the
        // dev dependencies of c, and c -dev-> e -> d neither.
        await repo('a', {
          'pubspec.yaml': pubspec('a', [], ['c']),
        });
        await repo('d', {'pubspec.yaml': pubspec('d'), ...breakingRelease});
        oceanRepo('c', ['d']);
        await repo('f', {
          'pubspec.yaml': pubspec('f', ['g']),
        });
        oceanRepo('g', [], ['h']);
        oceanRepo('h', ['d']);

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingRepos, isEmpty);
      });

      test('reports every repo of a diamond and between several ticket '
          'repos, sorted by name', () async {
        // a -> {c, b} -> d -> e -> f; x hangs off a, y depends on f only.
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['c', 'b', 'x']),
        });
        await repo('d', {
          'pubspec.yaml': pubspec('d', ['e']),
          ...breakingRelease,
        });
        await repo('f', {'pubspec.yaml': pubspec('f'), ...breakingRelease});
        oceanRepo('c', ['d']);
        oceanRepo('b', ['d']);
        oceanRepo('e', ['f']);
        oceanRepo('x');
        oceanRepo('y', ['f']);

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingRepos, ['b', 'c', 'e']);
      });

      test('reports no missing repos when the ocean graph is broken', () async {
        await ticketMissingC();
        oceanRepo('x', ['y']);
        oceanRepo('y', ['x']);

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingRepos, isEmpty);
      });
    });

    // .........................................................................
    group('throwWhenOutOfSync', () {
      test('passes silently for a ticket in sync', () async {
        await repo('a', {'pubspec.yaml': pubspec('a')});

        await localizer.throwWhenOutOfSync(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(messages, isEmpty);
      });

      test('lists the refs per repo and fails with an action hint', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        messages.clear();
        final repos = await nodes();

        await expectLater(
          IOOverrides.runZoned(
            () => localizer.throwWhenOutOfSync(
              ticketDir: ticket,
              repos: repos,
              ggLog: ggLog,
            ),
            getCurrentDirectory: () => ticket,
          ),
          throwsA(
            isA<Exception>().having(
              (e) => rmControls('$e'),
              'message',
              'Exception: References not localized in a.',
            ),
          ),
        );
        expect(messages, [
          '\na',
          '✗ a uses the published b instead of its checkout',
          '\nPlease run gg do localize '
              '(or gg do commit, which localizes itself).\n',
        ]);

        // Read-only: nothing was written.
        expect(await status(a), isEmpty);
      });

      test('names the ticket in the hint outside of its folder', () async {
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        messages.clear();
        final repos = await nodes();

        await expectLater(
          IOOverrides.runZoned(
            () => localizer.throwWhenOutOfSync(
              ticketDir: ticket,
              repos: repos,
              ggLog: ggLog,
            ),
            getCurrentDirectory: () => ticket.parent,
          ),
          throwsA(isA<Exception>()),
        );
        final name = path.basename(ticket.path);
        expect(
          messages.last,
          '\nPlease run gg do localize -i $name '
          '(or gg do commit -i $name, which localizes itself).\n',
        );
      });

      test(
        'warns about missing repos first, then fails for the refs only',
        () async {
          await ticketMissingC();
          messages.clear();

          await expectLater(
            localizer.throwWhenOutOfSync(
              ticketDir: ticket,
              repos: await nodes(),
              ggLog: ggLog,
            ),
            throwsA(
              isA<Exception>().having(
                (e) => rmControls('$e'),
                'message',
                'Exception: References not localized in a.',
              ),
            ),
          );
          final warning = missingWarning(['c']);
          expect(messages.take(warning.length), warning);
          expect(messages.skip(warning.length).first, '\na');
        },
      );

      test('only warns when nothing but repos are missing', () async {
        await ticketMissingC();
        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        messages.clear();

        await localizer.throwWhenOutOfSync(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(messages, missingWarning(['c']));
      });
    });

    // .........................................................................
    group('organization repos missing from the ocean', () {
      late MockGitHubPlatform gitHub;

      /// [localizer] for an ocean of organization `org`, which offers [repos].
      void orgOffers(List<String> repos, {bool listable = true}) {
        write(
          ocean,
          '.organizations',
          jsonEncode([
            Organization(name: 'org', url: 'https://github.com/org/').toMap(),
          ]),
        );
        gitHub = MockGitHubPlatform();
        final answer = when(() => gitHub.fetchOrgRepos('org'));
        if (listable) {
          answer.thenAnswer(
            (_) async => [
              for (final name in repos)
                Repository(
                  name: name,
                  httpsUrl: 'https://github.com/org/$name',
                ),
            ],
          );
        } else {
          answer.thenThrow(Exception('gh not authenticated'));
        }
        localizer = TicketLocalizer(
          ggLog: ggLog,
          processRunner: fakeRunner,
          missingOceanRepos: MissingOceanRepos(
            repoLists: OrganizationRepoLists(gitHubPlatform: gitHub),
            pubDevPackageExists: (_) async => true,
          ),
        );
      }

      /// A ticket {a, d}: a depends on the ocean's c, which depends on x —
      /// a repo of the organization the ocean lacks.
      Future<void> ticketMissingX() async {
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['c']),
        });
        await repo('d', {'pubspec.yaml': pubspec('d')});
        oceanRepo('c', ['x']);
      }

      setUp(OrganizationUtils.clearCache);
      tearDown(OrganizationUtils.clearCache);

      test('check reports them and is not in sync', () async {
        orgOffers(['a', 'c', 'd', 'x']);
        await ticketMissingX();

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingFromOcean.map((r) => r.repoName), ['x']);
        expect(
          result.missingFromOcean.single.manifestPath,
          path.join(ocean.path, 'org', 'c', 'pubspec.yaml'),
        );
        expect(result.isInSync, isFalse);
      });

      test('check reports none when the lookup fails', () async {
        await ticketMissingX();
        localizer = TicketLocalizer(
          ggLog: ggLog,
          processRunner: fakeRunner,
          missingOceanRepos: ThrowingMissingOceanRepos(),
        );

        final result = await localizer.check(
          ticketDir: ticket,
          repos: await nodes(),
        );

        expect(result.missingFromOcean, isEmpty);
      });

      test('throwWhenOutOfSync only warns about them', () async {
        orgOffers(['x']);
        await ticketMissingX();
        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        messages.clear();

        await localizer.throwWhenOutOfSync(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(messages, [
          '\n⚠️ Repos the ticket depends on, but not in the ocean:',
          '  - x (x in ${path.join(ocean.path, 'org', 'c', 'pubspec.yaml')})',
          startsWith('  Probably added to the organization'),
          'Run gg do add x in ${tmp.path} to clone them into the ocean.\n',
        ]);
      });

      group('throwWhenReposMissing', () {
        test('passes silently when nothing is missing', () async {
          orgOffers(['a', 'b']);
          await repo('a', {
            'pubspec.yaml': pubspec('a', ['b']),
          });
          await repo('b', {'pubspec.yaml': pubspec('b')});
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(messages, isEmpty);
        });

        test('fails naming the repos missing from the ocean and between the '
            'ticket repos, each with its command', () async {
          orgOffers(['x']);
          await ticketMissingC();
          // c also depends on x, which the ocean lacks.
          oceanRepo('c', ['d', 'x']);
          messages.clear();

          await expectLater(
            localizer.throwWhenReposMissing(ticketDir: ticket, ggLog: ggLog),
            throwsA(
              isA<Exception>().having(
                (e) => rmControls('$e'),
                'message',
                'Exception: The ocean lacks x. The ticket lacks c. '
                    'The reports above name the cause and the command.',
              ),
            ),
          );
          expect(
            messages,
            containsAllInOrder([
              'Run gg do add x in ${tmp.path} to clone them into the ocean.\n',
              'gg do commit, push, localize, review and publish add them to '
                  'the ticket by themselves; gg do add transitive for d adds '
                  'them right away.\n',
            ]),
          );
        });

        test('asks about the releases it is given instead of the recorded '
            'ones', () async {
          orgOffers(const []);
          // d recorded a major release, but the caller knows better.
          await ticketMissingC();
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
            breaking: const <String>{},
          );
          expect(messages, isEmpty);

          await ticketMissingC2();
          await expectLater(
            localizer.throwWhenReposMissing(
              ticketDir: ticket,
              ggLog: ggLog,
              breaking: {'d2'},
            ),
            throwsA(
              isA<Exception>().having(
                (e) => rmControls('$e'),
                'message',
                contains('The ticket lacks c2.'),
              ),
            ),
          );
        });

        test('passes a repo between when the release below it does not '
            'break', () async {
          orgOffers(const []);
          await ticketMissingC(increment: null);
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(messages, isEmpty);
        });

        test('fails when the search fails', () async {
          await ticketMissingX();
          localizer = TicketLocalizer(
            ggLog: ggLog,
            processRunner: fakeRunner,
            missingOceanRepos: ThrowingMissingOceanRepos(),
          );

          await expectLater(
            localizer.throwWhenReposMissing(ticketDir: ticket, ggLog: ggLog),
            throwsA(
              isA<Exception>().having((e) => '$e', 'message', contains('boom')),
            ),
          );
        });

        test('warns when the ocean graph does not build', () async {
          orgOffers(const []);
          // Only a breaking release makes the graph worth building.
          await repo('a', {'pubspec.yaml': pubspec('a'), ...breakingRelease});
          oceanRepo('x', ['y']);
          oceanRepo('y', ['x']);
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(
            messages.first,
            startsWith(
              '\n⚠️ The dependency graph of the ocean does not build:',
            ),
          );
          expect(messages.last, contains('gg do create graph'));
        });

        test('refreshes a stale ocean repo before blocking on it', () async {
          // c's checkout still depends on d; its remote dropped that edge.
          orgOffers(const []);
          await ticketMissingC();
          final freshness = MockRepoFreshness();
          final refreshed = <String>[];
          when(
            () => freshness.updateAll(
              ggLog: any(named: 'ggLog'),
              directories: any(named: 'directories'),
              workspacePath: any(named: 'workspacePath'),
            ),
          ).thenAnswer((invocation) async {
            final dirs =
                invocation.namedArguments[#directories] as List<Directory>;
            refreshed.addAll(dirs.map((d) => path.basename(d.path)));
            oceanRepo('c');
          });
          localizer = TicketLocalizer(
            ggLog: ggLog,
            processRunner: fakeRunner,
            missingOceanRepos: MissingOceanRepos(
              repoLists: OrganizationRepoLists(gitHubPlatform: gitHub),
              pubDevPackageExists: (_) async => true,
            ),
            repoFreshness: freshness,
          );
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(refreshed, ['c']);
          expect(messages, isEmpty);
        });

        test('still blocks when the refresh fails', () async {
          orgOffers(const []);
          await ticketMissingC();
          final freshness = MockRepoFreshness();
          when(
            () => freshness.updateAll(
              ggLog: any(named: 'ggLog'),
              directories: any(named: 'directories'),
              workspacePath: any(named: 'workspacePath'),
            ),
          ).thenThrow(Exception('c has uncommitted changes'));
          localizer = TicketLocalizer(
            ggLog: ggLog,
            processRunner: fakeRunner,
            missingOceanRepos: MissingOceanRepos(
              repoLists: OrganizationRepoLists(gitHubPlatform: gitHub),
              pubDevPackageExists: (_) async => true,
            ),
            repoFreshness: freshness,
          );

          await expectLater(
            localizer.throwWhenReposMissing(ticketDir: ticket, ggLog: ggLog),
            throwsA(
              isA<Exception>().having(
                (e) => rmControls('$e'),
                'message',
                'Exception: The ticket lacks c. '
                    'The reports above name the cause and the command.',
              ),
            ),
          );
          expect(
            messages,
            contains(
              '\n⚠️ Could not refresh the ocean copies checked above: '
              'c has uncommitted changes',
            ),
          );
        });

        test('warns about the organizations it could not list', () async {
          orgOffers(const [], listable: false);
          await ticketMissingX();
          messages.clear();

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(messages, [
            for (final line in uncheckedOrganizationReport(
              Organization(name: 'org', url: 'https://github.com/org/'),
              'gh not authenticated',
            ))
              rmControls(line),
          ]);
        });

        test(
          'warns about a dependency it cannot see, without blocking',
          () async {
            orgOffers(['a']);
            localizer = TicketLocalizer(
              ggLog: ggLog,
              processRunner: fakeRunner,
              missingOceanRepos: MissingOceanRepos(
                repoLists: OrganizationRepoLists(gitHubPlatform: gitHub),
                pubDevPackageExists: (package) async => package != 'secret',
              ),
            );
            await repo('a', {
              'pubspec.yaml': pubspec('a', ['secret']),
            });
            messages.clear();

            await localizer.throwWhenReposMissing(
              ticketDir: ticket,
              ggLog: ggLog,
            );

            expect(messages.first, startsWith('\n⚠️ secret (in '));
            expect(messages, contains(contains('gh repo view org/secret')));
          },
        );

        test('passes without an ocean', () async {
          await repo('a', {'pubspec.yaml': pubspec('a')});

          await localizer.throwWhenReposMissing(
            ticketDir: ticket,
            ggLog: ggLog,
          );

          expect(messages, isEmpty);
        });
      });
    });

    // .........................................................................
    group('baseline', () {
      test('records the dirty paths and the commit state of each git repo, '
          'keyed by its path', () async {
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        final b = await repo('b', {'pubspec.yaml': pubspec('b')});
        final noGit = Directory(path.join(ticket.path, 'x'))..createSync();
        await recordCommitted(b);
        write(a, 'pubspec.yaml', pubspec('a', ['b']));
        write(a, 'lib/new/wip.dart', '');

        final result = await localizer.baseline([a, b, noGit]);

        expect(result.keys, [a.path, b.path]);
        expect(result[a.path]!.dirtyPaths, {
          'pubspec.yaml',
          'lib/new/wip.dart',
        });
        expect(result[a.path]!.wasCommitted, isFalse);
        expect(result[b.path]!.dirtyPaths, isEmpty);
        expect(result[b.path]!.wasCommitted, isTrue);
      });

      test('does not count an unreadable state as committed', () async {
        // Without EOL conversion git's hash of the tree cannot be taken.
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        await recordCommitted(a);
        File(path.join(a.path, '.gitattributes')).deleteSync();

        final result = await localizer.baseline([a]);

        expect(result[a.path]!.dirtyPaths, {'.gitattributes'});
        expect(result[a.path]!.wasCommitted, isFalse);
      });
    });

    // .........................................................................
    group('localize', () {
      test('localizes every repo and resolves it in the given order', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        final b = await repo('b', {
          'pubspec.yaml': pubspec('b', ['c']),
        });
        await repo('c', {'pubspec.yaml': pubspec('c')});

        await localizer.localize(repos: await nodes(), ggLog: ggLog);

        // Pub reads overrides from the root only: a needs c as well.
        expect(overridesOf(a), contains('path: ../b'));
        expect(overridesOf(a), contains('path: ../c'));
        expect(overridesOf(b), contains('path: ../c'));
        expect(installs, [
          ['c', 'dart', 'pub', 'get'],
          ['b', 'dart', 'pub', 'get'],
          ['a', 'dart', 'pub', 'get'],
        ]);
      });

      test('upgrades the Dart dependencies with upgrade: true', () async {
        await repo('a', {'pubspec.yaml': pubspec('a')});

        await localizer.localize(
          repos: await nodes(),
          ggLog: ggLog,
          // ignore: deprecated_member_use_from_same_package
          upgrade: true,
        );

        expect(installs, [
          ['a', 'dart', 'pub', 'upgrade'],
        ]);
      });

      test('repairs a legacy npm link a moved folder broke', () async {
        // The backup keeps the original registry spec.
        final x = await repo('x', {
          'package.json': jsonEncode({
            'name': 'x',
            'version': '1.0.0',
            'dependencies': {'y': 'link:../org/y'},
          }),
          '.gg/gg_localize_refs_backup_ts.json': '{"y": "^1.0.0"}',
        });
        await repo('y', {'package.json': '{"name": "y", "version": "1.0.0"}'});

        await localizer.localize(repos: await nodes(), ggLog: ggLog);

        final manifest = jsonDecode(
          File(path.join(x.path, 'package.json')).readAsStringSync(),
        ) as Map<String, dynamic>;
        expect(manifest['dependencies'], {'y': 'link:../y'});
        expect(installs.map((i) => i.take(2).join(' ')), ['y npm', 'x npm']);
      });

      test('throws and installs nothing when localizing fails', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        write(a, 'pubspec_overrides.yaml', 'dependency_overrides: [');

        await expectLater(
          localizer.localize(repos: await nodes(), ggLog: ggLog),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('Failed to localize the refs of a'),
            ),
          ),
        );
        expect(messages.last, contains('Failed to localize refs for a'));
        expect(installs, [
          ['b', 'dart', 'pub', 'get'],
        ]);
      });
    });

    // .........................................................................
    group('commit', () {
      test('commits gg\'s changes; recordStateFor records the clean state of '
          'the repos it names', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        final b = await repo('b', {'pubspec.yaml': pubspec('b')});
        final baseline = await localizer.baseline([a, b]);

        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        await localizer.commit(
          repoDirs: [a, b],
          baseline: baseline,
          ggLog: ggLog,
          recordStateFor: {a.path},
        );

        for (final dir in [a, b]) {
          expect(await status(dir), isEmpty);
        }
        expect(await committed(a), isTrue);
        // b was not checked before and is not named.
        expect(await committed(b), isFalse);
        final log = await git(a, ['log', '--format=%s']);
        expect(const LineSplitter().convert(log).take(2), [
          '#gg: changed references to path',
          'Initial commit',
        ]);
        final changed = await git(a, ['show', '--name-only', '--format=']);
        expect(changed, contains('pubspec_overrides.yaml'));
      });

      test('does not mark unchecked work as committed', () async {
        // The user commits a new dependency with plain git, unchecked.
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        await repo('b', {'pubspec.yaml': pubspec('b')});
        await recordCommitted(a);
        write(a, 'pubspec.yaml', pubspec('a', ['b']));
        await git(a, ['commit', '-am', 'Use b']);
        final baseline = await localizer.baseline([a]);

        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        await localizer.commit(repoDirs: [a], baseline: baseline, ggLog: ggLog);

        expect(await status(a), isEmpty);
        expect(
          await git(a, ['log', '-1', '--format=%s']),
          '#gg: changed references to path',
        );
        // gg do commit still runs the checks and writes the CHANGELOG entry.
        expect(await committed(a), isFalse);
      });

      test('keeps a checked state valid', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        await recordCommitted(a);
        final baseline = await localizer.baseline([a]);

        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        await localizer.commit(repoDirs: [a], baseline: baseline, ggLog: ggLog);

        expect(await status(a), isEmpty);
        expect(await committed(a), isTrue);
      });

      test('leaves the user\'s work and manifest edits uncommitted', () async {
        // The user adds a dependency by hand while working on a feature.
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a'),
          'pubspec.lock': '# old lock\n',
          'pubspec_overrides.yaml': 'dependency_overrides:\n',
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        write(a, 'pubspec.yaml', pubspec('a', ['b']));
        write(a, 'pubspec.lock', '# resolved by the user\n');
        write(a, 'pubspec_overrides.yaml', '# edited by hand\n');
        write(a, 'lib/wip.dart', '');
        final baseline = await localizer.baseline([a]);
        final head = await git(a, ['rev-parse', 'HEAD']);

        await localizer.localize(repos: await nodes(), ggLog: ggLog);
        await localizer.commit(
          repoDirs: [a],
          baseline: baseline,
          ggLog: ggLog,
          recordStateFor: {a.path},
        );

        // One gg commit right on top: no prefix-less commit of the WIP.
        expect(await git(a, ['rev-parse', 'HEAD~1']), head);
        expect(await git(a, ['log', '-1', '--format=%s']), contains('#gg: '));
        final changed = const LineSplitter().convert(
          await git(a, ['show', '--name-only', '--format=']),
        );
        // A lock file is gg's output even when it was dirty before; an
        // overrides file edited by hand is not.
        expect(changed, unorderedEquals(['.gitignore', 'pubspec.lock']));
        expect(
          await status(a),
          unorderedEquals([
            'pubspec.yaml',
            'pubspec_overrides.yaml',
            'lib/wip.dart',
          ]),
        );
        expect(await committed(a), isFalse);
      });

      test('does nothing for a repo without gg changes', () async {
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        write(a, 'lib/wip.dart', '');
        final head = await git(a, ['rev-parse', 'HEAD']);

        await localizer.commit(
          repoDirs: [a],
          baseline: await localizer.baseline([a]),
          ggLog: ggLog,
        );

        expect(await git(a, ['rev-parse', 'HEAD']), head);
      });

      test('skips a folder without git and a repo in the middle of a '
          'merge', () async {
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        // A folder that merely holds an empty `.git` counts as none.
        final noGit = Directory(path.join(ticket.path, 'x'))..createSync();
        Directory(path.join(noGit.path, '.git')).createSync();
        write(a, 'pubspec_overrides.yaml', 'dependency_overrides:\n');
        write(noGit, 'pubspec_overrides.yaml', 'dependency_overrides:\n');
        // git refuses a partial commit until the merge is concluded.
        final head = await git(a, ['rev-parse', 'HEAD']);
        write(a, '.git/MERGE_HEAD', '$head\n');

        await localizer.commit(
          repoDirs: [a, noGit],
          baseline: const {},
          ggLog: ggLog,
        );

        expect(await git(a, ['rev-parse', 'HEAD']), head);
        expect(await status(a), ['pubspec_overrides.yaml']);
      });

      test(
        'commits every repo it can, then throws naming the failed ones',
        () async {
          // gg commits exist on feature branches only.
          final a = await repo('a', {
            'pubspec.yaml': pubspec('a'),
          }, onMain: true);
          final b = await repo('b', {'pubspec.yaml': pubspec('b')});
          write(a, 'pubspec_overrides.yaml', 'dependency_overrides:\n');
          write(b, 'pubspec_overrides.yaml', 'dependency_overrides:\n');

          await expectLater(
            localizer.commit(repoDirs: [a, b], baseline: {}, ggLog: ggLog),
            throwsA(
              isA<Exception>().having(
                (e) => e.toString(),
                'message',
                contains('Failed to commit the localized refs of a'),
              ),
            ),
          );
          expect(messages, contains(contains('Failed to commit a: ')));
          expect(await status(a), ['pubspec_overrides.yaml']);
          expect(await status(b), isEmpty);
        },
      );

      test('finds the baseline of a repo whose path is spelled '
          'differently', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a'),
          'pubspec_overrides.yaml': 'dependency_overrides:\n',
        });
        write(a, 'pubspec_overrides.yaml', '# edited by hand\n');
        final head = await git(a, ['rev-parse', 'HEAD']);
        final baseline = await localizer.baseline([
          Directory('${a.path}${path.separator}'),
        ]);

        await localizer.commit(repoDirs: [a], baseline: baseline, ggLog: ggLog);

        expect(baseline.keys, [path.normalize(a.path)]);
        expect(await git(a, ['rev-parse', 'HEAD']), head);
        expect(await status(a), ['pubspec_overrides.yaml']);
      });
    });

    // .........................................................................
    group('localizeAndCommit', () {
      /// A ticket where b (depending on c) localizes and a (depending on b)
      /// fails: an overrides file gg cannot parse, written after the
      /// baseline. b is on main, where gg cannot commit, with [bOnMain].
      Future<(Directory, Directory, Map<String, RepoBaseline>)> failingA({
        bool bOnMain = false,
      }) async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        final b = await repo('b', {
          'pubspec.yaml': pubspec('b', ['c']),
        }, onMain: bOnMain);
        await repo('c', {'pubspec.yaml': pubspec('c')});
        final baseline = await localizer.baseline([a, b]);
        write(a, 'pubspec_overrides.yaml', 'dependency_overrides: [');
        return (a, b, baseline);
      }

      /// Throws the error of a failed localization of a.
      final throwsLocalizingA = throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Failed to localize the refs of a'),
        ),
      );

      test('commits the repos localized before a failing one, leaves the '
          'failing one alone and rethrows its error', () async {
        final (a, b, baseline) = await failingA();
        final headA = await git(a, ['rev-parse', 'HEAD']);
        final repos = (await nodes())
            .where((n) => path.basename(n.directory.path) != 'c')
            .toList();

        await expectLater(
          localizer.localizeAndCommit(
            repos: repos,
            repoDirs: [a, b],
            baseline: baseline,
            ggLog: ggLog,
          ),
          throwsLocalizingA,
        );

        expect(overridesOf(b), contains('path: ../c'));
        expect(
          await git(b, ['log', '-1', '--format=%s']),
          '#gg: changed references to path',
        );
        expect(await status(b), isEmpty);
        expect(await git(a, ['rev-parse', 'HEAD']), headA);
        expect(await status(a), contains('pubspec_overrides.yaml'));
        expect(installs.map((i) => i.first), ['b']);
      });

      test('rethrows the error of the failing repo when committing the '
          'others fails too', () async {
        // gg commits exist on feature branches only.
        final (a, b, baseline) = await failingA(bOnMain: true);
        final repos = (await nodes())
            .where((n) => path.basename(n.directory.path) != 'c')
            .toList();

        await expectLater(
          localizer.localizeAndCommit(
            repos: repos,
            repoDirs: [a, b],
            baseline: baseline,
            ggLog: ggLog,
          ),
          throwsLocalizingA,
        );

        expect(messages, contains(startsWith('Failed to commit b: ')));
        expect(await status(b), contains('pubspec_overrides.yaml'));
      });
    });

    // .........................................................................
    group('outOfSync', () {
      test('lists the repos to localize in the given order, offline and '
          'without touching them', () async {
        final a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['c']),
        });
        final b = await repo('b', {'pubspec.yaml': pubspec('b')});
        final c = await repo('c', {
          'pubspec.yaml': pubspec('c', ['b']),
        });
        final heads = [
          for (final dir in [a, b, c]) await git(dir, ['rev-parse', 'HEAD']),
        ];
        messages.clear();

        final repos = await nodes();
        final outOfSync = await localizer.outOfSync(repos);

        expect(outOfSync.map((n) => path.basename(n.directory.path)), [
          for (final n in repos)
            if (const {'a', 'c'}.contains(path.basename(n.directory.path)))
              path.basename(n.directory.path),
        ]);
        expect(outOfSync.every(repos.contains), isTrue);
        expect(installs, isEmpty);
        expect(messages, isEmpty);
        expect([
          for (final dir in [a, b, c]) await git(dir, ['rev-parse', 'HEAD']),
        ], heads);
      });

      test('is empty for a ticket in sync', () async {
        await repo('a', {'pubspec.yaml': pubspec('a')});

        expect(await localizer.outOfSync(await nodes()), isEmpty);
      });
    });

    // .........................................................................
    group('localizeUnlocalized', () {
      test('leaves a ticket in sync untouched', () async {
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        final head = await git(a, ['rev-parse', 'HEAD']);

        final localized = await localizer.localizeUnlocalized(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(localized, isEmpty);
        expect(installs, isEmpty);
        expect(messages, isEmpty);
        expect(await git(a, ['rev-parse', 'HEAD']), head);
      });

      test('localizes only the out-of-sync repos, keeps the manifest edit '
          'of the user and reports nothing but the result', () async {
        final a = await repo('a', {'pubspec.yaml': pubspec('a')});
        final b = await repo('b', {'pubspec.yaml': pubspec('b')});
        final headB = await git(b, ['rev-parse', 'HEAD']);
        write(a, 'pubspec.yaml', pubspec('a', ['b']));
        messages.clear();

        final localized = await localizer.localizeUnlocalized(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(localized, ['a']);
        expect(messages, ['✓ Localized the references of a']);
        expect(installs.map((i) => i.first), ['a']);
        expect(overridesOf(a), contains('path: ../b'));
        expect(
          await git(a, ['log', '-1', '--format=%s']),
          '#gg: changed references to path',
        );
        expect(await status(a), ['pubspec.yaml']);
        expect(await git(b, ['rev-parse', 'HEAD']), headB);
      });

      test('reports a failed install', () async {
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        failingInstalls.add('a');
        messages.clear();

        await localizer.localizeUnlocalized(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(messages, [
          'Failed to execute dart pub get in a: offline',
          '✓ Localized the references of a',
        ]);
      });

      test('prints the details when localizing fails', () async {
        // gg commits exist on feature branches only.
        await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        }, onMain: true);
        await repo('b', {'pubspec.yaml': pubspec('b')});
        final repos = await nodes();
        messages.clear();

        await expectLater(
          localizer.localizeUnlocalized(
            ticketDir: ticket,
            repos: repos,
            ggLog: ggLog,
          ),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('Failed to commit the localized refs of a'),
            ),
          ),
        );
        expect(messages, contains('Executed dart pub get in a.'));
        expect(messages.last, startsWith('Failed to commit a: '));
      });

      test('localizes and warns about missing repos at the end', () async {
        final a = await ticketMissingC();
        messages.clear();

        final localized = await localizer.localizeUnlocalized(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );

        expect(localized, ['a']);
        expect(overridesOf(a), contains('path: ../b'));
        expect(messages, [
          '✓ Localized the references of a',
          ...missingWarning(['c']),
        ]);
      });

      test(
        'does not look for missing repos with warnMissingRepos: false',
        () async {
          await ticketMissingC();
          messages.clear();

          await localizer.localizeUnlocalized(
            ticketDir: ticket,
            repos: await nodes(),
            ggLog: ggLog,
            warnMissingRepos: false,
          );

          expect(messages, ['✓ Localized the references of a']);
        },
      );
    });

    // .........................................................................
    group('git-only repos', () {
      // A ticket {a, b, helm}: a depends on b (not localized), helm is a git
      // repo without a manifest, e.g. a Helm chart.
      late Directory a;
      late Directory helm;

      setUp(() async {
        a = await repo('a', {
          'pubspec.yaml': pubspec('a', ['b']),
        });
        await repo('b', {'pubspec.yaml': pubspec('b')});
        helm = await repo('helm', {'Chart.yaml': 'name: helm'});
      });

      test('are part of the ticket repos', () async {
        expect(
          (await nodes()).map((n) => path.basename(n.directory.path)),
          contains('helm'),
        );
      });

      test('are never out of sync', () async {
        final repos = await nodes();

        final status = await localizer.check(ticketDir: ticket, repos: repos);
        expect(status.unlocalized.keys, [a.path]);

        final outOfSync = await localizer.outOfSync(repos);
        expect(outOfSync.map((n) => n.directory.path), [a.path]);
      });

      test('are neither localized nor installed', () async {
        final head = await git(helm, ['rev-parse', 'HEAD']);

        await localizer.localize(repos: await nodes(), ggLog: ggLog);

        expect(overridesOf(a), contains('path: ../b'));
        expect(installs.map((i) => i.first), unorderedEquals(['a', 'b']));
        expect(await status(helm), isEmpty);
        expect(await git(helm, ['rev-parse', 'HEAD']), head);
      });

      test('pass throwWhenOutOfSync and localizeUnlocalized', () async {
        final localized = await localizer.localizeUnlocalized(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );
        expect(localized, ['a']);

        await localizer.throwWhenOutOfSync(
          ticketDir: ticket,
          repos: await nodes(),
          ggLog: ggLog,
        );
        expect(await status(helm), isEmpty);
      });

      test('alone are always in sync', () async {
        final helmOnly = [
          for (final node in await nodes())
            if (node.isGitOnly) node,
        ];

        expect(await localizer.outOfSync(helmOnly), isEmpty);
      });
    });

    group('addMissingBetween', () {
      late List<Set<String>> addCalls;
      late List<String> refreshed;
      late List<String> added;
      late Object? addError;
      late List<String>? claimed;

      /// Records its calls and puts [added] into the ticket, as
      /// `gg do add transitive for` does — then throws [addError], if any;
      /// answers [claimed], else [added].
      Future<List<String>> addReposBetween({
        required Directory ticketDir,
        required Set<String> releases,
        required GgLog ggLog,
      }) async {
        expect(ticketDir.path, ticket.path);
        addCalls.add(releases);
        for (final name in added) {
          write(ticket, '$name/pubspec.yaml', pubspec(name));
        }
        if (addError != null) {
          throw addError!;
        }
        return claimed ?? added;
      }

      /// [localizer] with an ocean refresh that runs [onRefresh].
      void refreshRuns([void Function()? onRefresh]) {
        final freshness = MockRepoFreshness();
        when(
          () => freshness.updateAll(
            ggLog: any(named: 'ggLog'),
            directories: any(named: 'directories'),
            workspacePath: any(named: 'workspacePath'),
          ),
        ).thenAnswer((invocation) async {
          final dirs =
              invocation.namedArguments[#directories] as List<Directory>;
          refreshed.addAll(dirs.map((d) => path.basename(d.path)));
          onRefresh?.call();
        });
        localizer = TicketLocalizer(
          ggLog: ggLog,
          processRunner: fakeRunner,
          repoFreshness: freshness,
        );
      }

      setUp(() {
        addCalls = <Set<String>>[];
        refreshed = <String>[];
        added = <String>['c'];
        addError = null;
        claimed = null;
        refreshRuns();
      });

      Future<List<String>> addMissing({
        Set<String>? breaking,
        bool withHook = true,
        bool strict = false,
      }) => localizer.addMissingBetween(
        ticketDir: ticket,
        addReposBetween: withHook ? addReposBetween : null,
        ggLog: ggLog,
        breaking: breaking,
        strict: strict,
      );

      test('adds the repos between the recorded breaking releases and the '
          'ticket repos, after refreshing their ocean copies', () async {
        await ticketMissingC();
        messages.clear();

        expect(await addMissing(), ['c']);

        expect(addCalls, [
          {'d'},
        ]);
        expect(refreshed, ['c']);
        expect(messages, [
          rmControls(addingBetweenMessage(['d'])),
        ]);
      });

      test('adds the repos between the releases it is given', () async {
        await ticketMissingC(increment: null);
        await ticketMissingC2();
        added = <String>['c2'];
        messages.clear();

        expect(await addMissing(breaking: {'d2'}), ['c2']);

        expect(addCalls, [
          {'d2'},
        ]);
        expect(refreshed, ['c2']);
      });

      test('adds nothing and refreshes nothing when no release '
          'breaks', () async {
        await ticketMissingC(increment: 'minor');
        messages.clear();

        expect(await addMissing(), isEmpty);
        expect(await addMissing(breaking: const <String>{}), isEmpty);

        expect(addCalls, isEmpty);
        expect(refreshed, isEmpty);
        expect(messages, isEmpty);
      });

      test('adds nothing when the refreshed ocean copy no longer lies '
          'between', () async {
        await ticketMissingC();
        // The remote of c dropped its edge to d.
        refreshRuns(() => oceanRepo('c'));
        messages.clear();

        expect(await addMissing(), isEmpty);

        expect(refreshed, ['c']);
        expect(addCalls, isEmpty);
        expect(messages, isEmpty);
      });

      test('adds nothing without a hook', () async {
        await ticketMissingC();

        expect(await addMissing(withHook: false), isEmpty);

        expect(refreshed, isEmpty);
        expect(messages, isEmpty);
      });

      group('when the ocean copy cannot be refreshed', () {
        setUp(() async {
          await ticketMissingC();
          refreshRuns(() => throw Exception('c has uncommitted changes'));
          messages.clear();
        });

        test('adds nothing and reports the repos and the error', () async {
          expect(await addMissing(), isEmpty);

          expect(addCalls, isEmpty);
          expect(messages, [
            for (final line in <String>[
              ...missingBetweenReport(['c'], breaking: ['d']),
              ...staleOceanReport('c has uncommitted changes'),
            ])
              rmControls(line),
          ]);
        });

        test('throws with strict', () async {
          await expectLater(
            addMissing(strict: true),
            throwsA(
              isA<Exception>().having(
                (e) => rmControls(e.toString()),
                'message',
                contains('The ticket lacks c. The reports above name'),
              ),
            ),
          );
          expect(addCalls, isEmpty);
        });
      });

      test('throws with strict when the add leaves a repo out', () async {
        await ticketMissingC();
        added = <String>[];
        claimed = <String>['c'];

        await expectLater(
          addMissing(strict: true),
          throwsA(
            isA<Exception>().having(
              (e) => rmControls(e.toString()),
              'message',
              contains('The ticket lacks c.'),
            ),
          ),
        );
      });

      test('passes with strict when every repo landed', () async {
        await ticketMissingC();

        expect(await addMissing(strict: true), ['c']);
      });

      test('reports a failing add and returns only what landed in the '
          'ticket', () async {
        await ticketMissingC();
        addError = Exception('c in ocean has uncommitted changes');
        messages.clear();

        // c landed before the add failed.
        expect(await addMissing(), ['c']);

        expect(messages, [
          rmControls(addingBetweenMessage(['d'])),
          for (final line in addBetweenFailedReport(
            ['c'],
            breaking: ['d'],
            error: 'c in ocean has uncommitted changes',
          ))
            rmControls(line),
        ]);
      });

      test('returns nothing when the add copied nothing', () async {
        await ticketMissingC();
        // The add claims c, but could not copy it.
        added = <String>[];
        claimed = <String>['c'];

        expect(await addMissing(), isEmpty);
        expect(addCalls, hasLength(1));
      });

      test('adds nothing without an ocean', () async {
        await repo('a', {'pubspec.yaml': pubspec('a'), ...breakingRelease});

        expect(await addMissing(), isEmpty);

        expect(addCalls, isEmpty);
        expect(messages, isEmpty);
      });
    });
  });
}
