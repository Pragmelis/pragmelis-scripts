# Contrat « catalogue » des scripts publics — version 1.0 (projet)

> Ce contrat dit la forme du fichier `<dossier>/catalog.json` de chaque dossier de ce dépôt, comment le lire, et ce
> qu'une version publiée garantit. Il est tenu par Pragmelis, propriétaire de ce dépôt. Ses
> fichiers : ce texte, le schéma commun `contract/catalog.schema.json`, un exemple validé `contract/example/`.
> **Statut : projet** ; la première version publiée et la version finale sont validées par Pragmelis.

## 1. Qui écrit, qui lit

| Rôle | Qui | Ce qu'il fait |
|---|---|---|
| Propriétaire | Pragmelis, pour la partie commune | tient ce texte, le schéma commun, le contrôle (`tools/`) et la répartition (§8) |
| Auteur d'un dossier | Pragmelis, pour chaque dossier (§8) | livre son dossier par demande de fusion, catalogue compris, validé contre la version visée ; une clé inconnue fait échouer |
| Consommateur | le portail Pragmelis 365 ; le client, pour l'empreinte | lit selon la règle du §4 ; ignore une clé inconnue de même majeure ; refuse une majeure inconnue en gardant sa dernière lecture valide |

## 2. Forme

```json
{
  "catalogVersion": "1.0",
  "folder": "sharepoint",
  "folderVersion": "1.0.0",
  "scripts": [
    {
      "name": "Invoke-SpsVersionLimits",
      "file": "sharepoint/Invoke-SpsVersionLimits.ps1",
      "version": "1.0.0",
      "publishedIn": "1.0.0",
      "sha256": "<64 hexadécimaux minuscules, des octets publiés>",
      "download": "https://github.com/Pragmelis/pragmelis-scripts/releases/download/sharepoint/v1.0.0/Invoke-SpsVersionLimits.ps1",
      "release": "https://github.com/Pragmelis/pragmelis-scripts/releases/tag/sharepoint/v1.0.0",
      "documentation": "https://github.com/Pragmelis/pragmelis-scripts/blob/sharepoint/v1.0.0/sharepoint/README.md#invoke-spsversionlimits",
      "summary": "Règle les limites de versions des bibliothèques listées par le manifeste.",
      "requirements": {
        "powershell": "7.4",
        "platform": "Windows",
        "module": "Microsoft.Online.SharePoint.PowerShell",
        "connection": "Interactive",
        "role": "SharePoint Administrator",
        "delegatedPermissions": [],
        "gdap": "SharePoint Administrator"
      },
      "gestures": [
        { "name": "Setting", "reversible": true, "confirm": "Medium",
          "risk": "Change la limite de versions des bibliothèques ; réversible en reposant l'ancienne limite." },
        { "name": "AutomaticTrimJob", "reversible": false, "confirm": "High",
          "risk": "Supprime des versions anciennes ; elles ne se récupèrent pas." },
        { "name": "DeleteBeforeDaysJob", "reversible": false, "confirm": "High",
          "risk": "Supprime les versions plus anciennes que l'âge choisi ; elles ne se récupèrent pas.",
          "solution": { "scenarios": ["Standard", "Aggressive"] } }
      ],
      "variants": [],
      "solution": {
        "levers": ["L4"],
        "reads": [ { "format": "manifest", "formatVersion": "1.1" } ],
        "step": "<étape d'exécution du levier>"
      }
    }
  ]
}
```

Les textes ci-dessus sont des exemples de forme : les vrais viennent de l'auteur du dossier.

## 3. Champs

**Enveloppe** — tous obligatoires, aucune autre clé.

| Champ | Type | Règle |
|---|---|---|
| `catalogVersion` | `"MAJEURE.MINEURE"` | version de ce contrat |
| `folder` | texte | nom du dossier de premier niveau ; égal au dossier où vit le fichier |
| `folderVersion` | semver `X.Y.Z` | version de dossier que ce catalogue prépare ou fige ; égale à l'étiquette à la release |
| `scripts` | liste | une entrée par script du dossier ; `name` unique |

**Entrée de script** — obligatoires sauf mention.

| Champ | Règle |
|---|---|
| `name` | nom du script, sans extension |
| `file` | chemin depuis la racine, dans `folder` ; le fichier existe |
| `version` | semver du script, égale à celle de son en-tête : une seule affectation de premier niveau d'un texte littéral à `$<Préfixe>ScriptVersion` |
| `publishedIn` | `folderVersion` de la première release qui porte cette `(name, version)` |
| `sha256` | SHA-256 des octets du fichier, recalculé, jamais recopié |
| `download` | `https://github.com/Pragmelis/pragmelis-scripts/releases/download/<folder>/v<publishedIn>/<nom du fichier>` exactement |
| `release` | `https://github.com/Pragmelis/pragmelis-scripts/releases/tag/<folder>/v<publishedIn>` exactement |
| `documentation` | commence par `https://github.com/Pragmelis/pragmelis-scripts/blob/<folder>/v<publishedIn>/<folder>/` |
| `summary` | texte brut, une phrase |
| `requirements` | `powershell` (version minimale), `platform`, `module` (ou `null`), `connection` (`Interactive` seul admis en 1.0), `role`, `delegatedPermissions` (liste), `gdap` (rôle GDAP suffisant, ou `null` si GDAP ne suffit pas) |
| `gestures` | liste ; chaque geste : `name`, `reversible`, `confirm` (`Medium` ou `High`), `risk` (texte brut), `solution` (facultatif, objet du dossier) |
| `variants` | liste, vide en 1.0 ; la forme d'une variante viendra par une MINOR |
| `solution` | facultatif ; objet propre au dossier, validé par `<folder>/solution.schema.json` |

**Validation de `solution`** : le contrôle rassemble les objets `solution` du catalogue en un document
`{ "scripts": [ … ], "gestures": [ … ] }` (ceux des scripts, puis ceux des gestes) et le valide contre
`<folder>/solution.schema.json`, que le dossier tient. Un catalogue qui porte un objet `solution` sans ce fichier est
refusé. Le contrôle lit le schéma commun et celui du dossier tels que la demande les porte ; un changement de schéma
est jugé par la relecture de la demande (§5).
Le `catalog.json` d'un dossier ne disparaît pas.

**`solution` pour `sharepoint/`** : au niveau du script, `levers` (liste sans doublon, parmi `L1`, `L2`, `L3`, `L4`,
`L6`, `L8`, `L8b` ; un levier nouveau ajoute sa valeur dans la release qui publie son script), `reads` (liste sans
doublon de `{ format, formatVersion }`), `step` ; au niveau d'un geste, `scenarios` (liste sans doublon, obligatoire
quand l'objet est présent). Un geste sans `solution` vaut pour tous les scénarios. Un consommateur compare
`reads[].formatVersion` à **l'égalité exacte** (`1.1` ne vaut pas `1.2`) ; la documentation de `sharepoint/` le dit.

Un lien ne porte ni segment `.` ou `..`, ni `%`, ni `\`, ni `?`, ni espace ; il prend exactement la forme du tableau ci-dessus, que le
contrôle recalcule.

Tous les textes sont du **texte brut** : un lecteur les affiche sans interpréter de balisage.

## 4. Règle de lecture du consommateur

1. Lister les releases du dépôt, **toutes les pages**.
2. Garder celles dont l'étiquette est `<folder>/v` suivi **exactement** de `X.Y.Z` (sans zéro initial ni suffixe ;
   toute autre étiquette est ignorée), et qui ne sont **ni brouillon ni pré-publication**.
3. Prendre la plus grande version sémantique de l'étiquette.
4. Lire `<folder>/catalog.json` **à cette étiquette** (jamais sur une branche) :
   `https://raw.githubusercontent.com/Pragmelis/pragmelis-scripts/<étiquette>/<folder>/catalog.json`, ou l'API
   `contents` avec `ref=<étiquette>` ; vérifier `catalogVersion`, puis `folder` et `folderVersion` contre l'étiquette.
5. Majeure inconnue, fichier illisible ou incohérent : garder la dernière lecture valide et dire depuis quand.
6. Un consommateur des objets `solution` ne lit qu'une **majeure de dossier** qu'il connaît ; sinon, il garde sa
   dernière lecture valide.

Le consommateur peut garder la liste des releases en cache : l'API anonyme de GitHub est limitée en débit. Une
étiquette contient une barre oblique (`sharepoint/v1.0.0`) : sa forme dans les adresses de téléchargement et de
lecture est éprouvée sur une release de démonstration avant la première release d'un dossier.

## 5. Versions

**Du contrat** (`catalogVersion`) : MINEURE = ajout d'un champ facultatif ; MAJEURE = retrait, renommage, champ
facultatif devenu obligatoire, ou sens changé. À une majeure, le consommateur se met à jour d'abord ; Pragmelis
nomme qui doit bouger.

**Du dossier** (`folderVersion`, étiquette) : PATCH = documentation seule ; MINOR = script ajouté ou version d'un script
montée ; MAJOR = script retiré, catalogue qui change de majeure, ou retrait, renommage ou sens changé dans
`<folder>/solution.schema.json`. Une étiquette n'est jamais reposée ni déplacée.

**Du script** (`version`) : celle de son en-tête ; MAJEURE si le format lu change ou si un geste change de nature.

## 6. Immuabilité

Une entrée `(name, version)` publiée est **figée en entier** : octets, `sha256`, `publishedIn`, liens, résumé,
prérequis, gestes, variantes, `solution`. Un changement, même d'un texte, demande une nouvelle `version` du script.
Une version de script ne recule jamais. Le contrôle du dépôt compare chaque demande au catalogue de **chaque
étiquette** `<folder>/v*` du dossier (seule une release publiée crée une étiquette) : une entrée présente à l'une
d'elles ne change pas ; aucune version ne descend sous celle de la plus grande étiquette ; `folderVersion` monte dès
qu'un script ou le catalogue change.

## 7. Ce qu'aucun fichier publié ne porte

Aucun identifiant (GUID), nom de tenant, adresse d'un tenant réel, identifiant d'audit, nom de client ; dans les
fichiers, les messages de commit, les demandes de fusion et les notes de release. Un gabarit d'adresse
(`https://{0}-admin.sharepoint.com`) est admis. Un manifeste d'audit, qui porte l'identifiant du tenant, n'entre
jamais dans ce dépôt, même en exemple.

## 8. Répartition

| Dossier | Auteur | Consommateurs | `catalogVersion` lue |
|---|---|---|---|
| `sharepoint/` | Pragmelis — audit du stockage SharePoint et OneDrive | portail Pragmelis 365 | 1.0 |
