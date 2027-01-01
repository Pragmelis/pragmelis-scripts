# `Invoke-SpsVersionLimits.ps1` : limites de versions

Version 1.0.4. Son empreinte SHA-256 est dans le [`README.md`](README.md) du dossier : vérifiez-la avant toute
exécution, comme le dit le [`README.md`](../README.md) du dépôt.

Ce script s'exécute sur le tenant du client, avec un compte nominatif qui détient le rôle Administrateur
SharePoint, avec l'accord formel du client et selon ses règles d'exploitation pour ce type de traitement.

**C'est l'étape 4 des actions que l'audit recommande.** Lancez-le après le contrôle de la rétention, les sites entiers, les
fichiers temporaires et les doublons. Attendez la fin de ses tâches avant les actions suivantes : un fichier archivé garde
toutes ses versions. Supprimez les anciennes versions avant d'archiver des fichiers. Si votre offre permet une nouvelle analyse de ces sites,
relancez un audit entre les deux : les volumes à archiver seront à jour.

## Prérequis

- Windows, avec Windows PowerShell 5.1 (présent sur Windows 10, Windows 11 et Windows Server).
- PowerShell 7.4 ou plus récent : le script se lance depuis PowerShell 7.
- Le module `Microsoft.Online.SharePoint.PowerShell`, installé pour Windows PowerShell 5.1 :
  `Install-Module Microsoft.Online.SharePoint.PowerShell -Scope CurrentUser`, dans une fenêtre Windows PowerShell. Le
  script le charge lui-même depuis PowerShell 7. Si la stratégie d'exécution de Windows PowerShell vaut `Restricted`,
  le module ne se charge pas : le script le dit et donne la commande qui y remédie, à voir avec la personne qui gère
  vos postes.
- Un **compte nominatif** qui détient le rôle **Administrateur SharePoint** du tenant de l'audit. La connexion est
  **interactive** : une fenêtre de connexion Microsoft s'ouvre, et un compte d'un autre tenant est refusé. Aucun
  secret, certificat ni application à enregistrer.
- L'**accord formel** du client pour ce traitement, et ses **règles d'exploitation** pour ce type de geste (fenêtre,
  validation, information des utilisateurs).

Le script contrôle ces prérequis au lancement, en un seul bloc, avant de lire la moindre bibliothèque : s'il en manque
un, il s'arrête, dit lequel et ce qui y remédie. Le **mode contrôle** (`-CheckOnly`) fait ces seuls contrôles,
connexion et rôle compris : il ne lit aucune bibliothèque, n'écrit rien, et rend un verdict par prérequis.

## Ce qu'il lit

Il lit le **manifeste** exporté depuis le portail Pragmelis avec l'audit, pour le levier des versions. Ce fichier
donne le scénario choisi (Prudent, Standard ou Agressif), et, pour chaque site retenu, son adresse et ses
bibliothèques. Il ne lit, en plus, que les fichiers qu'il a lui-même écrits et qu'on lui donne : la liste de
périmètre (ci-dessous) et, en mode suivi, le journal d'une exécution. Il n'envoie rien à Pragmelis.

Il peut lire aussi une **liste de périmètre**, pour n'agir que sur une partie du manifeste. Le script l'écrit
lui-même, avec toutes les bibliothèques du manifeste (`-ExportScopePath`, sans connexion) : un fichier CSV que l'on
ouvre dans Excel, dont on retire les lignes des bibliothèques à laisser de côté, sans rien changer d'autre. Donnée
ensuite par `-ScopePath`, elle ne fait que restreindre le manifeste : une ligne qui n'y est pas, ou une liste écrite
pour un autre manifeste, la fait refuser entière, avant toute connexion, et le script nomme chaque ligne fautive.
Certains noms y portent une apostrophe de plus, par exemple `Contrats;'+33` : elle empêche le tableur de lire une partie
du nom comme une formule. Gardée ou effacée dans la liste, elle ne gêne pas le script ; pour `-ExcludeLibrary`, écrivez le
nom sans elle. Un saut de ligne dans un nom y devient une espace.

Si Excel affiche chaque ligne dans une seule cellule, ne l'enregistrez pas : il est réglé sur un autre séparateur. Ouvrez la
liste par **Données > À partir d'un fichier texte/CSV**, séparateur point-virgule, puis retirez les lignes. Sinon, la liste
peut être refusée en entier : rien n'est alors fait.

**Ce fichier porte l'identifiant de votre tenant et les adresses de vos sites.** Gardez-le privé : ne le publiez pas,
ne le joignez jamais à un signalement ou à une demande d'aide, et supprimez-le après usage. Il en va de même de la
liste de périmètre et du journal que le script écrit.

## Ce qu'il fait, geste par geste

Il ne traite que les sites que l'audit a classés en **mode automatique**. Il lit d'abord le réglage de versions de
toutes leurs bibliothèques, avant le moindre geste : si une lecture est refusée, il s'arrête sans rien écrire. Il
affiche alors un **récapitulatif** (tenant, scénario, dates d'analyse, sites et bibliothèques retenus ou laissés de
côté, gestes réversibles et irréversibles prévus) et demande une **confirmation, refusée par défaut** : une réponse
vide vaut non, et rien n'est fait. Puis, pour chacune des bibliothèques retenues :

1. **Il relit le réglage de versions de la bibliothèque**, juste avant d'agir. Si la première lecture d'un site
   échoue, le site est refusé (`Refused` au journal), sans aucune écriture. C'est le cas d'un site verrouillé, mais aussi
   d'un site dont l'adresse a changé ou d'une bibliothèque supprimée : Microsoft ne dit pas toujours laquelle de ces
   causes est la bonne.
2. **Il règle la bibliothèque en limites automatiques de versions** de Microsoft, si elle ne l'est pas déjà.
   **Réversible.** Le journal garde, pour chaque bibliothèque, le réglage lu avant le geste et la commande
   `Set-SPOListVersionPolicy` qui le remet (limite du nombre de versions, de versions mineures s'il y en avait une, et
   durée de conservation) ; si la lecture n'a pas tout rendu, il le dit, et il faut noter le réglage avant d'exécuter.
   On peut aussi revenir au réglage depuis les paramètres de versions de la bibliothèque. Revenir au réglage ne rend pas les versions déjà
   supprimées par les gestes 3 et 4.
3. **Il fait supprimer par Microsoft les versions existantes que les limites automatiques ne garderaient pas.**
   **Irréversible** : les versions supprimées ne passent pas par la corbeille et ne se récupèrent pas.
4. **Aux scénarios Standard et Agressif seulement**, il fait supprimer par Microsoft, dans ces bibliothèques, les
   versions plus anciennes que l'âge que l'audit a retenu pour le site. **Irréversible**, de même. La suppression se
   fait **bibliothèque par bibliothèque** : elle touche toutes les versions plus anciennes que cet âge dans la
   bibliothèque, y compris celles de fichiers que l'audit n'a pas listés.

Chaque geste irréversible demande une confirmation. Les versions soumises à une rétention ne sont pas supprimées :
Microsoft les garde jusqu'à leur échéance. Les suppressions sont des
tâches que Microsoft exécute de son côté, sur des heures ou des jours : le script ne les attend pas. Son journal
donne, pour chacune, la commande qui en suit l'avancement et celle qui l'arrête. Arrêter une tâche ne rend pas les
versions déjà supprimées.

## Ce qu'il ne fait pas

- **Pas de traitement fichier par fichier en version 1.0.4.** Les suppressions des gestes 3 et 4 portent sur des
  bibliothèques entières, jamais sur une liste de fichiers.
- Il ne traite pas les sites que l'audit a classés en mode par âge : en version 1.0.4, aucun geste n'est fait sur eux,
  et le journal les nomme.
- Il n'abaisse aucune limite de versions, et ne change aucun autre réglage que celui du geste 2.
- Il ne règle aucun OneDrive : une adresse de OneDrive est refusée, sans effet sur les autres sites.
- Il ne lit ni ne modifie le contenu des fichiers, les permissions ou les partages.

## Exécution

Toujours un **contrôle**, puis une **simulation d'abord** : avec `-WhatIf`, le script se connecte et lit, affiche le
récapitulatif, n'écrit rien, et son journal dit ce qu'il ferait. Relisez ce journal, puis relancez sans `-WhatIf`.

```powershell
# 1. Contrôle des prérequis : un verdict par prérequis, aucune lecture de bibliothèque, aucune écriture.
.\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifeste.json -CheckOnly

# 2. Facultatif : la liste de périmètre, à réduire dans Excel.
.\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifeste.json -ExportScopePath .\perimetre.csv

# 3. Simulation : connexion et lectures, récapitulatif, aucune écriture.
.\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifeste.json -ScopePath .\perimetre.csv -WhatIf

# 4. Exécution : récapitulatif, confirmation, puis une confirmation par geste irréversible.
.\Invoke-SpsVersionLimits.ps1 -ManifestPath .\manifeste.json -ScopePath .\perimetre.csv -ExcludeLibrary 'Archives projet'
```

`-ExcludeLibrary` laisse de côté les bibliothèques nommées, chacune comme une valeur à part, séparées par des
virgules : `-ExcludeLibrary 'Archives projet', 'Contrats'`. Une valeur qui ne désigne aucune bibliothèque du manifeste
(une faute de frappe, par exemple) est refusée avant toute connexion, et le script la nomme : rien n'est fait tant
qu'elle n'est pas corrigée.

`-Confirm:$false` passe la confirmation du récapitulatif et celles des gestes irréversibles : le récapitulatif reste
affiché et écrit au journal, qui note que la confirmation a été donnée par paramètre. Ne l'employez qu'après avoir lu
le récapitulatif d'une simulation.

Le journal (JSON) est écrit à côté du manifeste, sauf si `-LogPath` en donne un autre. Le script crée son fichier dès
le lancement, avant toute connexion, et le garde ouvert jusqu'à la fin : un `-LogPath` déjà présent (celui d'une
exécution précédente, par exemple) ou impossible à créer est refusé avant tout geste, et aucune autre exécution ne
peut écraser ni supprimer le journal pendant celle-ci. Si ce fichier ne peut plus être écrit à la fin (un lecteur réseau
coupé entre-temps, par exemple), le journal va dans un nouveau fichier à côté, ou à défaut dans le dossier temporaire de
votre compte : gardez le chemin que le script affiche en dernier. Les messages du script et de son journal sont en anglais.

## Suivi des tâches

Les suppressions sont des tâches que Microsoft exécute de son côté. Pour suivre leur avancement, relancez le script en
**mode suivi** sur le journal d'une exécution :

```powershell
.\Invoke-SpsVersionLimits.ps1 -FollowJournal .\Invoke-SpsVersionLimits-20261211-090000.json
```

Il se connecte comme pour une exécution (même compte, même tenant, rôle vérifié), lit chez Microsoft l'état de
chaque tâche que le journal liste, sans rien écrire dans le tenant, puis affiche pour chacune le site, la
bibliothèque, l'état et ce que Microsoft en dit, avec la commande qui l'arrête tant qu'elle n'est pas terminée. Il
écrit un **journal de suivi** daté à côté du journal suivi (ou là où `-LogPath` le dit), jamais sur un fichier qui
existe : son fichier est créé avant la lecture de la première tâche et gardé jusqu'à la fin. Un journal de simulation,
d'un autre script ou d'un autre tenant que celui de la connexion est refusé avant toute lecture. Relancez-le pour
suivre les tâches dans le temps.

Microsoft ne donne que la **dernière tâche** de chaque bibliothèque. Si une autre tâche a été demandée depuis, par une
nouvelle exécution ou à la main, l'état affiché est `OtherJob` : le script dit laquelle Microsoft a rendue et dans quel
état elle est, au lieu de l'attribuer à celle du journal. Une exception : une tâche du même geste, demandée dans les
cinq minutes qui suivent la fin de l'exécution, garde l'état donné par Microsoft, sans `OtherJob`. Cette marge couvre
l'écart possible entre l'horloge de votre poste et celle de Microsoft.

Pour copier une commande du journal (retour au réglage, suivi ou arrêt d'une tâche, relance d'une tâche refusée),
lisez-le par PowerShell : **ne copiez jamais une commande depuis le fichier ouvert dans un éditeur**, où une lettre
accentuée d'une adresse est écrite sous la forme `\u00d1`. La première ligne, le script l'affiche toute prête en fin
d'exécution, le chemin du journal entre apostrophes : copiez-la telle quelle, plutôt que de remplacer
`<chemin du journal>` à la main. Chaque commande sort entière, sur sa ligne, sous le nom de sa bibliothèque :

```powershell
$journal = Get-Content -LiteralPath '<chemin du journal>' -Raw | ConvertFrom-Json
$journal.libraries | Where-Object revert | ForEach-Object { "# $($_.name) : retour au réglage d'avant"; $_.revert }
$journal.footer.jobs | ForEach-Object { "# $($_.name) : suivi, puis arrêt de la tâche"; $_.follow; $_.stop }
$journal.libraries | Where-Object reason -like '*-Site *' | ForEach-Object { "# $($_.name) : tâche refusée"; $_.reason }
```

Ces commandes sont celles du module de SharePoint Online : elles ne répondent que dans une fenêtre où **le module est
chargé** et **une session ouverte**, avec le même compte Administrateur SharePoint. Dans une nouvelle fenêtre
PowerShell 7, une fois le journal lu comme ci-dessus :

```powershell
Import-Module Microsoft.Online.SharePoint.PowerShell -UseWindowsPowerShell
Connect-SPOService -Url $journal.header.adminUrl
```

Dans ces commandes, la bibliothèque est désignée par son identifiant, écrit `-List ([guid]'…')`. Gardez cette forme :
écrit seul entre apostrophes, l'identifiant serait lu comme un nom de bibliothèque, et la commande répondrait qu'elle
ne la trouve pas.
