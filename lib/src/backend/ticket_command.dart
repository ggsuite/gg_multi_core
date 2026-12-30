// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:io';

import 'package:path/path.dart' as path;

/// Returns [command] the way it has to be typed in [workingDir] to act on
/// the ticket in [ticketDir].
///
/// A message that names a command uses this, so the user can copy the
/// command and run it right where the message appeared:
/// * Inside the ticket folder, a repository of the ticket included, a
///   command finds its ticket by itself: [command] stays as it is.
/// * Anywhere else the ticket is named: `gg do push -i <ticket>`. The path is
///   relative to [workingDir] — in the workspace root just the name of the
///   ticket — and written with forward slashes, which every shell takes. A
///   path with a space is quoted.
///
/// Only for commands that take `-i`. Give [command] with all its other
/// options, `-i` is appended. [workingDir] defaults to the current directory.
String ticketCommand(
  String command, {
  required Directory ticketDir,
  String? workingDir,
}) {
  final from = path.absolute(workingDir ?? Directory.current.path);
  final ticket = path.absolute(ticketDir.path);
  if (path.equals(ticket, from) || path.isWithin(ticket, from)) {
    return command;
  }

  final input = path.relative(ticket, from: from).replaceAll(r'\', '/');
  return '$command -i ${input.contains(' ') ? '"$input"' : input}';
}
