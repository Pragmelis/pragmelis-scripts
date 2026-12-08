# Scripts publics Pragmelis

*Public PowerShell scripts that apply the recommendations of Pragmelis audits of Microsoft 365 tenants. Documentation
is in French.*

Ce dépôt publie les scripts PowerShell qui appliquent, si vous le décidez, les actions recommandées par un audit
Pragmelis de votre tenant Microsoft 365. Ils sont facultatifs : chaque action peut aussi se faire à la main, en suivant
les recommandations du portail Pragmelis 365.

**Un administrateur de votre tenant les exécute lui-même**, sous son propre compte. Pragmelis n'exécute aucun de ces
scripts chez vous ; ses audits ne font que lire votre tenant.

## Organisation

Un dossier par solution (`sharepoint/`, …). Chaque dossier porte :

- ses scripts ;
- son `README.md` : ce que fait chaque script, geste par geste, ce qui est réversible ou non, ses prérequis ;
- son `catalog.json` : la liste des scripts, leur version et leur empreinte SHA-256.

La racine, le contrat du catalogue (`contract/`) et le contrôle du dépôt (`tools/`) sont tenus par Pragmelis.

## Télécharger un script

Téléchargez un script uniquement depuis la page **Releases** du dépôt, dans la release de son dossier (par exemple
`sharepoint/v1.0.0`), jamais depuis l'onglet *Code* ni depuis une branche. Téléchargez dans le même dossier le script et
le `catalog.json` de cette release : le catalogue donne l'empreinte attendue. Les prérequis de chaque script (version de
PowerShell, module, rôle d'administration) sont dans le `README.md` de son dossier.

## Avant d'exécuter : dans cet ordre, jamais l'inverse

1. **Vérifiez l'empreinte.** Elle doit être égale au champ `sha256` du script dans le `catalog.json` de la même
   release. Cette commande compare les deux pour vous (remplacez `Mon-Script` par le nom du script, sans `.ps1`) :

   ```powershell
   $catalogue = Get-Content -LiteralPath .\catalog.json -Raw | ConvertFrom-Json
   $attendu   = ($catalogue.scripts | Where-Object name -eq 'Mon-Script').sha256
   $calcule   = (Get-FileHash -LiteralPath .\Mon-Script.ps1 -Algorithm SHA256).Hash
   if ($attendu -and $calcule -ieq $attendu) { 'Empreinte conforme.' }
   else { 'EMPREINTE DIFFÉRENTE : ne pas exécuter ce fichier.' }
   ```

2. **Seulement si elle est conforme**, débloquez le fichier :

   ```powershell
   Unblock-File -LiteralPath .\Mon-Script.ps1
   ```

   Windows marque tout fichier téléchargé ; tant que cette marque est là, la stratégie d'exécution `RemoteSigned`
   refuse un script non signé. Débloquer, c'est autoriser le script à s'exécuter : on ne le fait qu'après avoir vérifié
   son empreinte. Ne baissez pas pour autant la stratégie d'exécution de la machine (`Unrestricted` ou `Bypass`).

3. **Simulez d'abord.** Lancez toujours le script une première fois avec `-WhatIf` : il affiche ce qu'il ferait, sans
   rien changer. Relisez cette liste, puis lancez-le sans `-WhatIf`. Avant chaque geste irréversible, le script vous
   demande une confirmation : ne la désactivez pas (`-Confirm:$false`).

## Pour un intégrateur : lire le catalogue

La règle de lecture est dans [`contract/CATALOGUE.md`](contract/CATALOGUE.md), section 4 : lire le catalogue de la
release publiée la plus récente du dossier (le numéro de version le plus élevé), jamais celui d'une branche.

## Contribuer, signaler

Ce dépôt n'accepte aucune contribution de code extérieure : une demande de fusion venue de l'extérieur n'est pas
fusionnée (voir [`CONTRIBUTING.md`](CONTRIBUTING.md)). Pour signaler une faille, une erreur ou proposer une
amélioration : le signalement privé décrit dans [`SECURITY.md`](SECURITY.md). Pour une question d'utilisation : votre
interlocuteur Pragmelis (consultant ou revendeur).

## Licence

MIT, voir [`LICENSE`](LICENSE) (texte officiel, en anglais). Les scripts sont fournis tels quels, sans garantie.
