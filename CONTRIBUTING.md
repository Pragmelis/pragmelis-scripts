# Contribuer

## Qui écrit dans ce dépôt

Seul Pragmelis écrit dans ce dépôt : la partie commune (racine, contrat du catalogue, contrôle) et chaque dossier de
solution (répartition : [`contract/CATALOGUE.md`](contract/CATALOGUE.md), section 8).

**Aucune demande de fusion extérieure n'est fusionnée.** Ces scripts s'exécutent avec des droits d'administrateur chez
les clients : chaque ligne doit venir de Pragmelis, qui en répond. Merci de ne pas proposer de code. Une erreur, une
correction ou une idée se signale en privé (voir [`SECURITY.md`](SECURITY.md)) ; si Pragmelis la retient, elle l'écrit
elle-même, dans une nouvelle version.

## Comment un changement entre dans le dépôt

- Chaque changement passe par une demande de fusion qui ne touche **qu'un seul dossier**, ou que la partie commune ; la
  relecture avant la fusion le vérifie.
- Le contrôle automatique (`check`) vérifie chaque demande : catalogue, empreintes, versions, et absence de coordonnée
  de tenant (identifiant ou adresse de tenant, identifiant d'audit). Il ne reconnaît ni un nom de client ni un nom
  d'utilisateur : la relecture avant la fusion les cherche. Il se lance aussi sur un poste :

  ```powershell
  pwsh -NoProfile -File tools/Test-PragmelisScripts.ps1 -Mode PullRequest -BaseRef <base> -HeadRef <tête>
  ```

- Le script déclare `[CmdletBinding(SupportsShouldProcess)]`, sans quoi `-WhatIf` n'atteint pas ses gestes ; chaque
  geste passe par `$PSCmdlet.ShouldProcess` d'une commande déclarée `SupportsShouldProcess`, avec
  `ConfirmImpact = 'High'` pour un geste irréversible (la valeur `confirm` du geste au catalogue) ; rien ne change le
  tenant hors de ce garde. La relecture avant la fusion le vérifie.
- Un fichier publié ne porte jamais d'identifiant de tenant, d'adresse de site, d'identifiant d'audit ni de nom de
  client, ni dans son texte, ni dans son nom, ni dans un message de commit (contrat, section 7).

## Versions

- **Script** : la version écrite dans son en-tête.
- **Dossier** : `folderVersion` du catalogue, égale à l'étiquette `<dossier>/vX.Y.Z` de sa release.
- **Contrat** : `catalogVersion`.

Une version publiée ne change jamais : toute modification, même d'un texte, donne une nouvelle version du script
(contrat, sections 5 et 6).

## Releases

**Chaque release est décidée explicitement par Pragmelis, une à une**, parce qu'elle change ce que le portail
Pragmelis 365 propose à ses utilisateurs. Elle est préparée en brouillon sur un commit contrôlé, puis publiée ; après la
publication, Pragmelis vérifie que les fichiers téléchargeables portent bien les empreintes du catalogue.

Une étiquette n'est jamais reposée ni déplacée.
