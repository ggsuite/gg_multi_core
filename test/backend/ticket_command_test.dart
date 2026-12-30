// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:gg_multi_core/gg_multi_core.dart';
import 'package:path/path.dart' as path;
import 'package:test/test.dart';

void main() {
  // Nothing here touches the file system: the paths need not exist.
  final root = path.join(path.absolute('workspace'), 'root');
  final ticketDir = Directory(path.join(root, 'fix_login'));

  String run(String workingDir, {Directory? ticket}) => ticketCommand(
    'gg do push',
    ticketDir: ticket ?? ticketDir,
    workingDir: workingDir,
  );

  group('ticketCommand(command, ticketDir, workingDir)', () {
    group('leaves the command as it is', () {
      test('in the ticket folder', () {
        expect(run(ticketDir.path), 'gg do push');
      });

      test('in the ticket folder spelled differently', () {
        expect(run('${ticketDir.path}${path.separator}.'), 'gg do push');
      });

      test('in a repository of the ticket', () {
        expect(run(path.join(ticketDir.path, 'repo', 'lib')), 'gg do push');
      });
    });

    group('names the ticket with -i', () {
      test('by its name in the workspace root', () {
        expect(run(root), 'gg do push -i fix_login');
      });

      test('by its relative path in another ticket', () {
        expect(
          run(path.join(root, 'other_ticket', 'repo')),
          'gg do push -i ../../fix_login',
        );
      });

      test('in a ticket whose name starts with the same characters', () {
        expect(
          run(path.join(root, 'fix_login_2')),
          'gg do push -i ../fix_login',
        );
      });

      test('with its folder when the ticket lies in the tickets folder', () {
        expect(
          run(root, ticket: Directory(path.join(root, 'tickets', 'L1'))),
          'gg do push -i tickets/L1',
        );
      });

      test('in quotes when the path contains a space', () {
        expect(
          run(root, ticket: Directory(path.join(root, 'fix login'))),
          'gg do push -i "fix login"',
        );
      });

      test('after the other options of the command', () {
        expect(
          ticketCommand(
            'gg do publish --continue',
            ticketDir: ticketDir,
            workingDir: root,
          ),
          'gg do publish --continue -i fix_login',
        );
      });
    });

    test('takes the current directory by default', () {
      String inFolder(String folder) => IOOverrides.runZoned(
        () => ticketCommand('gg do push', ticketDir: ticketDir),
        getCurrentDirectory: () => Directory(folder),
      );

      expect(inFolder(root), 'gg do push -i fix_login');
      expect(inFolder(ticketDir.path), 'gg do push');
    });
  });
}
