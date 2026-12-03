<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Read git config values the way git writes them

## Motivation

- `RepoFolderResolver.remoteUrl` tells the remote of a checkout. Much in
  this package builds on it: finding a checkout by its remote
  (`resolveByRemoteUrl`), `RepoIdentity`, the urls in a `ticket.json` and
  the organization of a repo
- It read the `url =` line of `.git/config` as raw text. But git does not
  store every value as it is: it writes a backslash as `\\`
- A remote that is a Windows path, `C:\work\x.git`, stands in the config
  as `C:\\work\\x.git`. It came back with doubled backslashes and did not
  match the same path anywhere else, so the checkout was not found
- Whoever asks for the remote should get the value git means, not the way
  git stores it

## Strategy

- Read a config value the way git writes it, in one small public method
- Cover what git itself writes: quotes, escapes, comments, whitespace
- Leave out what git never writes instead of guessing
- Test against a config written by a real git, not by hand

## configValue

- New static method `RepoFolderResolver.configValue(raw)`. It takes the
  text after the `=` of a config line and returns the value git reads
- Quotes are removed; whitespace inside quotes is kept
- The escapes `\\`, `\"`, `\n`, `\t` and `\b` are resolved
- An inline comment — `#` or `;` outside quotes — is dropped, and so is
  the whitespace around the value
- A line continuation, a trailing `\`, is not joined with the next line:
  git never writes one, so the value keeps its backslash
- `remoteUrl` now hands the value of its `url =` line to `configValue`

## Result

- `remoteUrl` returns `C:\work\x.git` for a remote added as
  `C:\work\x.git`, the same text every other place uses
- `resolveByRemoteUrl` finds checkouts whose remote is a Windows path, and
  a `ticket.json` names the path as it was given
- Remote urls without escapes, like `https://` and `git@` urls, come back
  as before

## Tests

- A test runs `git init` and `git remote add origin` with the Windows path
  `C:\work\remotes\gg_foo.git`. It checks that the config holds the doubled
  backslashes and that `remoteUrl` returns the path unchanged
- `configValue` is tested for every escape, for quotes with whitespace
  inside, for comments inside and outside quotes and for a trailing
  backslash
- `CLAUDE.md` names `remoteUrl` and `configValue` in the table of
  `RepoFolderResolver`

## Open Points

- `remoteUrl` still takes the first `url =` line of the config, whatever
  section it belongs to. A repo whose first remote is not `origin` reports
  the url of that remote
- A line written as `url=x`, without spaces, is not found
- Both were so before this change; git itself writes `url = x`
