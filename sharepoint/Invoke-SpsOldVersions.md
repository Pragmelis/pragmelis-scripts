# `Invoke-SpsOldVersions.ps1` : anciennes versions, fichier par fichier

Version 1.0.0. Son empreinte SHA-256 est dans le [`README.md`](README.md) du dossier : vérifiez-la avant toute
exécution, comme le dit le [`README.md`](../README.md) du dépôt.

Ce script s'exécute sur le tenant du client, avec un compte nominatif qui détient le rôle Administrateur
SharePoint, avec l'accord formel du client et selon ses règles d'exploitation pour ce type de traitement.

Ce script traite les sites que `Invoke-SpsVersionLimits.ps1` laisse de côté : ceux pour lesquels l'audit retient les
versions selon leur âge, et non selon les limites automatiques de Microsoft. Il ne retire que des versions des fichiers de
la liste, selon l'âge et le nombre écrits sur chaque ligne. Dans la liste livrée par le portail, ce sont les versions que
l'audit a comptées.

## Ce qu'il faut savoir avant de le lancer

- **C'est l'étape 4 des actions que l'audit recommande.** Lancez-le après le contrôle de la rétention, les sites entiers,
  les fichiers temporaires et les doublons. Un fichier archivé garde toutes ses versions.
  Supprimez les anciennes versions avant d'archiver des fichiers. Si votre offre permet une nouvelle analyse de ces sites,
  relancez un audit entre les deux : les volumes à archiver seront à jour.
- **Il ne retire pas toutes les versions des fichiers que l'audit propose d'archiver ou de supprimer.** Quand l'audit
  compte une ancienne version avec son fichier, elle n'est pas dans la liste, et le script n'y touche pas. Un fichier que
  l'audit propose d'archiver dès le scénario Prudent garde ainsi toutes ses anciennes versions, même après un nouvel audit.
- **Les versions vont à la corbeille du site.** Elles peuvent être restaurées tant qu'elles y sont ; une fois celle-ci
  vidée, le retrait est **irréversible**.
- **L'espace n'est pas libéré par le script.** Les versions comptent dans le stockage du tenant tant que la corbeille du
  site n'est pas vidée, par vous ou par Microsoft au bout de 93 jours. Le script ne vide aucune corbeille.
  Un nouvel audit ne montre plus ces Go parmi les gains, même au vidage des corbeilles : Microsoft ne lui donne pas la liste
  des versions mises en corbeille. Seule exception : si l'audit propose d'archiver le site entier, il compte toute sa taille.
  Ces Go occupent pourtant toujours le stockage.
- **Sur un site que votre compte n'administre pas, le script vous demande d'abord votre accord.** Si vous acceptez, le
  compte en devient **administrateur** pendant que le script y travaille, peut alors en voir le contenu, puis le droit est
  retiré. L'ajout et le retrait figurent au journal d'audit du tenant. Vous pouvez aussi refuser, donner le droit vous-même
  dans le centre d'administration SharePoint, puis relancer le script : il ne retire jamais un droit qu'il n'a pas donné.
- **Ne fermez pas la fenêtre pendant qu'il travaille sur un site où il a ajouté ce droit** : il n'aurait pas le temps de le
  retirer. Le droit resterait sur ce site, à vérifier et à retirer à la main. Pour arrêter le script, utilisez Ctrl+C.
- **La liste peut être partielle.** Un audit nomme au plus 50 000 fichiers. Le récapitulatif dit combien de fichiers de vos
  sites n'y figurent pas : ils restent tels quels.
- **N'ajoutez et ne modifiez aucune ligne de la liste** : le script ne les distingue pas de celles de l'audit, et pourrait
  retirer des versions que l'audit n'a pas comptées. Vous pouvez seulement en retirer.
- **Le script lit les versions par une partie du module de Microsoft qui n'est pas documentée.** Il n'accepte donc que la
  version du module avec laquelle il a été essayé. Une mise à jour peut l'arrêter, sans dégât.
- **Une version que vous avez restaurée repart** si vous relancez le script avec la même liste : retirez d'abord de la
  liste la ligne de ce fichier.

## Prérequis

- Windows, avec Windows PowerShell 5.1, et PowerShell 7.4 ou plus récent : le script se lance depuis PowerShell 7.
- Le module `Microsoft.Online.SharePoint.PowerShell`, **dans la version avec laquelle le script a été essayé**. Dans une
  fenêtre Windows PowerShell :
  `Install-Module Microsoft.Online.SharePoint.PowerShell -RequiredVersion 16.0.27911.12000 -Scope CurrentUser`. Si une autre
  version est déjà installée, ajoutez `-Force` : les deux restent côte à côte, et le script charge celle qu'il lui faut. Si
  l'autre est déjà chargée dans la fenêtre, il demande d'en ouvrir une nouvelle, avant la connexion. Si la stratégie
  d'exécution de Windows PowerShell vaut `Restricted`, sa valeur d'origine sur un poste Windows, le module ne se charge
  pas : le script donne la commande qui y remédie, à taper dans une fenêtre neuve avant de le relancer. Voyez-le d'abord
  avec la personne qui gère vos postes.
- Un **compte nominatif** de ce tenant, qui détient le rôle **Administrateur SharePoint**. La connexion est interactive.
  Aucun secret, certificat ni application à enregistrer.
- L'**accord formel** du client pour ce traitement, et ses **règles d'exploitation** pour ce type de geste.

Le **mode contrôle** (`-CheckOnly`) vérifie ces prérequis, connexion et rôle compris. Il ne lit aucun site et n'écrit rien.

## Ce qu'il lit

Il lit le **manifeste** exporté depuis le portail Pragmelis et la **liste des fichiers** (`liste.csv`) livrée avec lui. Les
deux restent dans le même dossier. Il n'envoie rien à Pragmelis.

Vous pouvez réduire ce qu'il traite de deux façons :

- **par fichier** : retirez des lignes de `liste.csv`, dans Excel par exemple. Le script dit que la liste a changé, et
  continue ;
- **par bibliothèque** : `-ExportScopePath` écrit la liste des bibliothèques, sans connexion. Retirez-en les lignes à
  laisser de côté, puis donnez-la par `-ScopePath`. Une ligne qui n'est pas dans le manifeste la fait refuser entière.

Dans ces fichiers, certains noms portent une apostrophe de plus, par exemple `Contrats;'+33`. Elle empêche le tableur de
lire une partie du nom comme une formule. Un saut de ligne dans un nom y devient une espace. Le fichier ou la bibliothèque
garde son vrai nom ; gardée ou effacée, l'apostrophe ne gêne pas le script.

Si Excel affiche chaque ligne dans une seule cellule, ne l'enregistrez pas : il est réglé sur un autre séparateur. Ouvrez
le fichier par **Données > À partir d'un fichier texte/CSV**, en choisissant son séparateur (celui de la première ligne),
puis retirez les lignes. Sinon, la liste peut être refusée en entier, et rien n'est alors fait ; dans `liste.csv`, il arrive
aussi que seules les lignes devenues illisibles soient laissées de côté, avec la raison au journal : leurs fichiers ne changent pas.

Excel réécrit aussi les nombres de 12 chiffres ou plus, par exemple `1,23457E+11`, et le script ne sait plus les lire. Cela ne
concerne qu'un fichier dont l'audit a compté environ 100 Go d'anciennes versions ou plus (colonne `removedBytes`) : si vous
enregistrez `liste.csv` dans Excel, ce fichier est laissé de côté, avec la raison au journal, et rien n'y est retiré. Pour qu'il
soit traité, retirez les lignes dans un éditeur de texte au lieu d'Excel.

**Ces fichiers portent l'identifiant de votre tenant, les adresses de vos sites et des noms de fichiers.** Gardez-les
privés, ne les joignez jamais à une demande d'aide, et supprimez-les après usage. Il en va de même du journal.

## Ce qu'il fait

1. **Il lit** quels sites votre compte administre.
2. **Il demande le droit sur les autres**, dont il affiche la liste. La réponse par défaut est non : ces sites sont alors
   laissés tels quels. `-Confirm:$false` ne l'accorde jamais.
3. **Il lit tous les fichiers de la liste** dans les sites déjà ouverts à votre compte, affiche un récapitulatif, puis
   demande l'accord de retirer. La réponse par défaut est non.
4. **Il travaille site par site.** Il donne le droit si vous l'avez accepté, relit les fichiers, envoie les versions à la
   corbeille, relit encore, puis retire le droit, même en cas d'échec.

Dans chaque fichier, il retire les versions qui avaient atteint l'âge retenu à la date de l'audit. Restent toujours :

- la version courante et la dernière version publiée ;
- toutes les versions créées après celle que l'audit a vue comme courante ;
- le fichier entier, s'il porte plus d'anciennes versions que l'audit n'en a compté. Le journal le dit.

Un fichier supprimé, sous rétention, ou qui n'est plus dans la bibliothèque où l'audit l'a vu est laissé tel
quel, avec la raison. S'il est supprimé entre la demande de retrait et la relecture, le journal le dit. Un site dont l'audit a
vu la bibliothèque de conservation n'est pas ouvert : Microsoft y refuse le retrait.

**Pendant l'exécution, ne déplacez aucun fichier vers une bibliothèque que vous avez retirée du périmètre.** Le script lit où
se trouve chaque fichier juste avant de demander le retrait, par lots de 20 fichiers. Un fichier déplacé après cette lecture peut
encore perdre ses anciennes versions, surtout si Microsoft ralentit le script : l'attente peut alors durer plusieurs dizaines de minutes.
Elles se restaurent depuis la corbeille du site tant qu'elle n'est pas vidée.

## Exécution

```powershell
# 1. Contrôle des prérequis : aucune lecture de site, aucune écriture.
.\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifeste.json -CheckOnly

# 2. Simulation : lit les sites que votre compte administre, ne retire rien, ne donne aucun droit.
.\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifeste.json -WhatIf

# 3. Exécution : question sur le droit s'il en manque un, récapitulatif, puis question sur le retrait.
.\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifeste.json
```

Les sites que votre compte n'administre pas sont dits `NotVerified` par la simulation : elle ne peut pas les lire. Elle en
donne seulement les chiffres de l'audit.

`-Confirm:$false` passe la question du retrait. Ne l'employez qu'après avoir lu une simulation.

Le **journal** est écrit à côté du manifeste, une ligne par fait, au fil de l'exécution. Il donne pour chaque fichier les
versions retirées, ou la raison de n'avoir rien retiré. Un état `Unknown` veut dire que la connexion a été perdue avant la
vérification : relancez le script sur la même liste, il relit le fichier. Les messages du script et du journal sont en
anglais.

## Si l'exécution a été coupée

Le script retire le droit même en cas d'échec ou d'arrêt par Ctrl+C. S'il n'y parvient pas après trois essais, il s'arrête et
dit à l'écran quel droit retirer, sur quel site. Une fenêtre fermée de force ou un poste éteint ne lui en laisse pas le temps :
**votre compte reste alors administrateur d'un site**, et rien ne peut l'afficher sur le moment.

Avant de donner un droit, le script écrit donc une trace dans votre profil Windows
(`%LOCALAPPDATA%\Invoke-SpsOldVersions`) : le site, **l'adresse de votre compte**, la date et le chemin du journal. Il l'efface
dès que le site confirme que le droit est retiré. L'adresse n'est jamais dans le journal, et rien n'est envoyé.

Si une trace est restée, l'exécution suivante la montre avant de se connecter et demande si vous avez vérifié ce site. La
réponse par défaut est non : elle s'arrête alors, sans rien faire. `-Confirm:$false` ne répond pas à cette question.

**Le script ne retire jamais lui-même un droit resté d'une exécution précédente** : il ne peut pas le distinguer d'un droit que
vous auriez donné depuis. À vous de le faire : centre d'administration SharePoint, Sites actifs, le site, Appartenance,
Administrateurs du site. Retirez-en le compte affiché, sauf si vous lui avez donné ce droit vous-même. Relancez ensuite le
script et répondez oui : la trace est effacée et l'exécution continue.

Cela vaut **pour le même compte Windows, sur le même poste**. Ailleurs, la trace n'est pas visible ; le récapitulatif liste
toujours les sites que votre compte administre déjà, avec la marche à suivre pour les vérifier. Si le script ne peut pas lire une trace, il
dit qu'il ne sait pas et montre tous les sites de la liste à vérifier.

```powershell
# Reprendre l'exécution coupée dans le même journal, une fois le site vérifié.
.\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifeste.json -ResumeJournal .\Invoke-SpsOldVersions-20261216-090000.jsonl

# Si l'exécution coupée avait une liste de bibliothèques (-ScopePath), redonner la même.
.\Invoke-SpsOldVersions.ps1 -ManifestPath .\manifeste.json -ScopePath .\perimetre.csv -ResumeJournal .\Invoke-SpsOldVersions-20261216-090000.jsonl
```

Une reprise se fait avec les mêmes fichiers que l'exécution coupée : le manifeste, `liste.csv` et, s'il y en avait une, la
liste de bibliothèques. Si l'un manque, est ajouté ou a changé, le script refuse avant toute connexion : il traiterait sinon
ce que vous aviez laissé de côté. Il refuse aussi le journal d'une simulation. Pour traiter autre chose, lancez une nouvelle
exécution, sans `-ResumeJournal`.

**Avant de reprendre, regardez la fin du journal.** Si la fenêtre s'est fermée pendant une demande, des versions ont pu partir à
la corbeille du site sans que rien ne le dise : la reprise ne les signale pas et ne les compte pas. Les lignes `Intended` écrites
après la dernière ligne `Files`, ou toutes s'il n'y a aucune ligne `Files`, donnent les fichiers et les versions demandés.
Vérifiez-les dans la corbeille du site. Faites-le avant : la reprise écrit à la suite dans le même journal, et ces lignes n'y
sont plus les dernières.

## Ce qu'il ne fait pas

- Il ne vide aucune corbeille et ne supprime aucun fichier.
- Il ne change aucun réglage de versions, aucun partage, aucun groupe, aucun propriétaire.
- Il ne traite aucun OneDrive.
- Il n'a pas de mode suivi : il ne lance aucune tâche chez Microsoft, tout est fait quand il se termine.
