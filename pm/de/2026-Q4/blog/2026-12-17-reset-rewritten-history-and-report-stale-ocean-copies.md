<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Umgeschriebene Historie zurücksetzen, veraltete Ocean-Kopien melden

## Motivation

- `RepoFreshness` hat einen Checkout abgelehnt, dessen Remote-Historie
  umgeschrieben wurde: Nach einem Force-Push sehen die alten Commits wie
  ungepushte Commits aus. Der Checkout galt als `unpushedCommits` und blieb
  dauerhaft auf seinem alten Stand
- `TicketLocalizer.addMissingBetween` aktualisiert die Ocean-Kopien der
  Repos dazwischen, bevor es sie hinzufügt. Schlug das fehl, gab es
  kommentarlos eine leere Liste zurück. Der Aufrufer sah nichts Fehlendes,
  die Publish-Prüfung `throwWhenReposMissing` lehnte das Ticket später ab

## Umgeschriebene Historie zurücksetzen

- Bevor `RepoFreshness` `unpushedCommits` meldet, fragt es
  `git cherry <upstream> HEAD`
- Ist jeder vorausliegende Commit mit `-` markiert, hat der Remote dieselbe
  Änderung unter anderem Hash: Die Historie wurde umgeschrieben, nichts
  davon ist lokale Arbeit
- Der alte Stand bleibt auf `backup/<branch>-before-reset-<yyyymmdd-hhmmss>`
  (`RepoFreshness.backupBranchName`), dann wird der Checkout mit
  `git reset --hard` auf den Upstream gesetzt
- Das Log meldet `Reset <label> to <upstream>: its history was rewritten
  on the remote. The old state stays on <backup>.`; ein Dry Run meldet
  `Would reset …` und ändert nichts
- Ein einziger eigener Commit (`+`) blockiert weiterhin als
  `unpushedCommits`

## Eine Kopie melden, die nicht aktualisiert werden kann

- `addMissingBetween` loggt jetzt `missingBetweenReport` und
  `staleOceanReport`, wenn die Aktualisierung scheitert: welche Repos fehlen
  und warum ihre Ocean-Kopie bleibt, wie sie ist
- Neuer Parameter `strict`: Er wirft
  `The ticket lacks <repos>. The reports above name the cause and the
  command.` für jedes Repo, das weiterhin fehlt, egal ob die Aktualisierung
  oder das Hinzufügen gescheitert ist. Ohne ihn blockiert nichts, wie bisher

## Tests

- Echte git-Repositories: Ein Remote mit per Force-Push geändertem Commit
  wird zurückgesetzt und der Backup-Branch zeigt auf den alten Stand, ein
  Dry Run ändert nichts, ein eigener Commit obendrauf blockiert weiterhin
- `addMissingBetween`: die Meldungen bei gescheiterter Aktualisierung;
  `strict` wirft bei gescheiterter Aktualisierung und bei einem Repo, das
  das Hinzufügen ausließ, und läuft durch, wenn jedes Repo angekommen ist

## Offene Punkte

- Backup-Branches bleiben im Checkout; nichts räumt alte auf
