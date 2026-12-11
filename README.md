# Scripts publics Pragmelis

*PowerShell scripts that apply the recommendations of Pragmelis audits of Microsoft 365 tenants. Documentation is in
French.*

Ces scripts PowerShell appliquent, si vous le décidez, les actions recommandées par un audit Pragmelis de votre tenant
Microsoft 365. Ils sont facultatifs : chaque action peut aussi se faire à la main.

Chaque script s'exécute sur le tenant du client, avec un compte nominatif qui détient le rôle que le `README.md` de son
dossier demande (pour `sharepoint/`, le rôle Administrateur SharePoint), avec l'accord formel du client et selon ses
règles d'exploitation pour ce type de traitement.

Un dossier par solution. Le `README.md` du dossier liste ses scripts, avec pour chacun ce qu'il fait, sa version, son
empreinte SHA-256 et le lien vers sa documentation : un fichier `.md` du même nom que le script (prérequis, ce qu'il
fait, exécution).

## Lancer un script

1. Téléchargez le script depuis ce dépôt.
2. Vérifiez que c'est la bonne version : son empreinte doit être celle du `README.md` de son dossier.

   ```powershell
   (Get-FileHash -LiteralPath .\Mon-Script.ps1 -Algorithm SHA256).Hash.ToLowerInvariant()
   ```

   Si elle diffère, n'exécutez pas le fichier.
3. Débloquez-le, seulement après cette vérification : `Unblock-File -LiteralPath .\Mon-Script.ps1`.
4. Simulez d'abord avec `-WhatIf` : le script affiche ce qu'il ferait, sans rien changer. Relisez, puis relancez sans
   `-WhatIf`. Ne désactivez pas la confirmation qu'il demande avant un geste irréversible.

## Contribuer

Les changements passent par une demande de fusion, relue par Pragmelis avant d'être fusionnée. Pour signaler une faille
ou une erreur : voir [`SECURITY.md`](SECURITY.md).

## Licence

MIT, voir [`LICENSE`](LICENSE). Les scripts sont fournis tels quels, sans garantie.
