<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Ursache und Befehle für jede Freshness-Blockade nennen

## Motivation

- `RepoFreshnessException` listete die blockierten Repositories und endete
  mit `Commit, push or stash the changes, then run the command again.`
- Für einen Checkout, der nur seinen Remote spiegelt, ist das der falsche
  Rat, und für ungepushte Commits gab es gar keinen Hinweis — meist eine
  auf dem Remote umgeschriebene Historie

## Änderung

- `RepoBlocker.hints(dir)` nennt die wahrscheinliche Ursache und die
  Befehle, die den Zustand für den Checkout in `dir` auflösen:
  - ungespeicherte Änderungen: `git -C <dir> stash --include-untracked`
  - Stashes: `git -C <dir> stash list`, `git -C <dir> stash clear`
  - Feature-Branch: `git -C <dir> checkout main`
  - ungepushte Commits: wahrscheinlich eine umgeschriebene Historie;
    ansehen mit `git -C <dir> log --oneline "@{u}..HEAD"`, verwerfen mit
    `git -C <dir> branch backup/before-reset` und
    `git -C <dir> reset --hard "@{u}"`
- Jeder Befehl steht in einer eigenen Zeile und `@{u}` ist in
  Anführungszeichen, damit er in bash, PowerShell und cmd gleich läuft; ein
  Ordner mit Leerzeichen wird ebenfalls gequotet
- `updateAll` übergibt den absoluten Ordner jedes blockierten Repositories
  (`RepoFreshnessException.paths`), die Befehle laufen also von überall

## Tests

- Die Hinweise jeder Blockade, das Quoting, der Bericht von `updateAll`
  mit den Befehlen für jeden Ordner, ein Label ohne Pfad
