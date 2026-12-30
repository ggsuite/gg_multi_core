<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Name the ticket in the commands of messages

## Motivation

- Many messages name the command to run next, such as
  `Please run gg do localize.`
- Inside a ticket folder the command finds its ticket by itself. In the
  workspace root it does not: copied from the message, it fails with
  `Not inside a ticket folder`
- The workspace root is a usual place to work in, because Windows cannot move
  a ticket folder a terminal sits in

## Strategy

- One function decides for all messages how a command has to be typed
- One rule: name the ticket when the current directory lies outside of it.
  Whether the user typed `-i` does not matter
- Name the ticket so that the command works right there, not only in the
  workspace root

## ticketCommand

- `ticketCommand(command, ticketDir: …)` returns the command unchanged in the
  ticket folder and in its repositories, and appends `-i <ticket>` anywhere
  else
- The value is the path from the current directory to the ticket, because the
  name alone is only found in the workspace root
- The path has forward slashes, which every shell takes, and quotes when it
  contains a space
- `-i` comes last, behind the other options of the command

| Current directory       | Command                      |
| ----------------------- | ---------------------------- |
| `<root>/fix_login`      | `gg do push`                 |
| `<root>/fix_login/repo` | `gg do push`                 |
| `<root>`                | `gg do push -i fix_login`    |
| `<root>/other_ticket`   | `gg do push -i ../fix_login` |

## The messages

- `TicketLocalizer.throwWhenOutOfSync` names `gg do localize` and
  `gg do commit` this way
- `PublishPlanner` does so for `gg do configure-publish` and
  `--config <file>` when it needs an answer and no terminal is there

## Tests

- The current directory can be passed as `workingDir`, so the tests of the
  function touch no files
- The tests of the messages override the current directory for their own zone
  only, with `IOOverrides.runZoned`

## Open Points

- `gg do add` has no `-i`, so messages that name it stay as they are
