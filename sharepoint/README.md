# sharepoint

Scripts de l'audit du stockage SharePoint et OneDrive de Pragmelis. Chacun applique un levier recommandé par l'audit ;
sa documentation (prérequis, ce qu'il fait, exécution) est dans le fichier `.md` qui porte son nom.

| Script | Ce qu'il fait | Version | Empreinte SHA-256 | Documentation |
|---|---|---|---|---|
| `Invoke-SpsVersionLimits.ps1` | règle les bibliothèques en limites automatiques de versions de Microsoft, puis fait supprimer par Microsoft les versions que ces limites ne garderaient pas et, aux scénarios Standard et Agressif, celles plus anciennes que l'âge retenu (irréversible ; Microsoft les détermine au jour de l'exécution, pas au jour de l'audit) | 1.0.4 | `1603286dd7048c3df2d21a7da89b09b56bd753e09a9746decb3618a385be9759` | [`Invoke-SpsVersionLimits.md`](Invoke-SpsVersionLimits.md) |
| `Invoke-SpsOldVersions.ps1` | envoie à la corbeille de chaque site les anciennes versions que l'audit a comptées, fichier par fichier, sur les sites pour lesquels l'audit retient les versions selon leur âge (irréversible une fois la corbeille vidée) | 1.0.0 | `26e9544456b7fb784f02e8d94d4fb501f9a6ca641e2fbe344925a07da863df4b` | [`Invoke-SpsOldVersions.md`](Invoke-SpsOldVersions.md) |

Ces deux scripts sont l'étape 4 des actions que l'audit recommande : contrôle de la rétention, sites entiers (1), fichiers
temporaires (2), doublons (3), **anciennes versions (4)**, gros fichiers (5), fichiers froids (6), corbeilles (7).
Supprimez les anciennes versions avant d'archiver des fichiers. Si votre offre permet une nouvelle analyse de ces sites,
relancez un audit entre les deux : les volumes à archiver seront à jour.

Avant toute exécution, vérifiez l'empreinte du fichier téléchargé comme le dit le [`README.md`](../README.md) du dépôt.
