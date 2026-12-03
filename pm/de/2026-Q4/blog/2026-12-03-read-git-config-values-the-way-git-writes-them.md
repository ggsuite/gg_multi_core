<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Werte der git-Config so lesen, wie git sie schreibt

## Motivation

- `RepoFolderResolver.remoteUrl` liefert das Remote eines Checkouts. Vieles
  in diesem Paket baut darauf auf: einen Checkout über sein Remote finden
  (`resolveByRemoteUrl`), `RepoIdentity`, die URLs in einer `ticket.json`
  und die Organisation eines Repos
- Es las die Zeile `url =` aus `.git/config` als rohen Text. git speichert
  aber nicht jeden Wert so, wie er ist: Einen Backslash schreibt es als `\\`
- Ein Remote, das ein Windows-Pfad ist, `C:\work\x.git`, steht in der
  Config als `C:\\work\\x.git`. Es kam mit doppelten Backslashes zurück und
  passte nirgends zum selben Pfad, also wurde der Checkout nicht gefunden
- Wer nach dem Remote fragt, soll den Wert bekommen, den git meint, nicht
  die Art, wie git ihn speichert

## Strategie

- Einen Config-Wert so lesen, wie git ihn schreibt, in einer kleinen
  öffentlichen Methode
- Abdecken, was git selbst schreibt: Anführungszeichen, Escapes,
  Kommentare, Leerraum
- Weglassen, was git nie schreibt, statt zu raten
- Gegen eine Config testen, die ein echtes git geschrieben hat, nicht von
  Hand

## configValue

- Neue statische Methode `RepoFolderResolver.configValue(raw)`. Sie nimmt
  den Text nach dem `=` einer Config-Zeile und gibt den Wert zurück, den
  git liest
- Anführungszeichen fallen weg; Leerraum in Anführungszeichen bleibt
- Die Escapes `\\`, `\"`, `\n`, `\t` und `\b` werden aufgelöst
- Ein Kommentar in der Zeile — `#` oder `;` außerhalb von
  Anführungszeichen — fällt weg, ebenso der Leerraum um den Wert
- Eine Fortsetzungszeile, ein `\` am Ende, wird nicht mit der nächsten
  Zeile verbunden: git schreibt nie eine, also behält der Wert seinen
  Backslash
- `remoteUrl` gibt den Wert seiner Zeile `url =` jetzt an `configValue`

## Ergebnis

- `remoteUrl` liefert `C:\work\x.git` für ein Remote, das als
  `C:\work\x.git` hinzugefügt wurde — denselben Text, den jede andere
  Stelle nutzt
- `resolveByRemoteUrl` findet Checkouts, deren Remote ein Windows-Pfad ist,
  und eine `ticket.json` nennt den Pfad so, wie er angegeben wurde
- Remote-URLs ohne Escapes, etwa `https://`- und `git@`-URLs, kommen wie
  bisher zurück

## Tests

- Ein Test führt `git init` und `git remote add origin` mit dem
  Windows-Pfad `C:\work\remotes\gg_foo.git` aus. Er prüft, dass die Config
  die doppelten Backslashes enthält und `remoteUrl` den Pfad unverändert
  liefert
- `configValue` wird für jedes Escape getestet, für Anführungszeichen mit
  Leerraum darin, für Kommentare innerhalb und außerhalb von
  Anführungszeichen und für einen Backslash am Ende
- `CLAUDE.md` nennt `remoteUrl` und `configValue` in der Tabelle von
  `RepoFolderResolver`

## Offene Punkte

- `remoteUrl` nimmt weiterhin die erste Zeile `url =` der Config, egal zu
  welchem Abschnitt sie gehört. Ein Repo, dessen erstes Remote nicht
  `origin` ist, meldet die URL dieses Remotes
- Eine Zeile `url=x` ohne Leerzeichen wird nicht gefunden
- Beides war schon vor dieser Änderung so; git selbst schreibt `url = x`
