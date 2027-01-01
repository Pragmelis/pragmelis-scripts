# sharepoint

Scripts de l'audit du stockage SharePoint et OneDrive de Pragmelis. Chacun applique un levier recommandé par l'audit ;
sa documentation (prérequis, ce qu'il fait, exécution) est dans le fichier `.md` qui porte son nom.

| Script | Ce qu'il fait | Version | Empreinte SHA-256 | Documentation |
|---|---|---|---|---|
| `Invoke-SpsVersionLimits.ps1` | règle les bibliothèques en limites automatiques de versions de Microsoft, puis fait supprimer par Microsoft les versions que ces limites ne garderaient pas et, aux scénarios Standard et Agressif, celles plus anciennes que l'âge retenu (irréversible ; Microsoft les détermine au jour de l'exécution, pas au jour de l'audit) | 1.0.4 | `1603286dd7048c3df2d21a7da89b09b56bd753e09a9746decb3618a385be9759` | [`Invoke-SpsVersionLimits.md`](Invoke-SpsVersionLimits.md) |

Avant toute exécution, vérifiez l'empreinte du fichier téléchargé comme le dit le [`README.md`](../README.md) du dépôt.
