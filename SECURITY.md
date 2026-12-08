# Sécurité

## Signaler une faille

Par le **signalement privé** de GitHub : onglet *Security*, bouton *Report a vulnerability* (un compte GitHub est
nécessaire). Ce formulaire sert aussi à signaler une erreur dans un script ou à proposer une amélioration : seul
Pragmelis le lit. Ne décrivez jamais une faille dans une demande de fusion.

**Ne joignez jamais**, même à un signalement privé : un journal d'exécution, le nom de votre organisation ou de votre
tenant, un identifiant de tenant, une adresse de site, un nom ou une adresse d'utilisateur, un fichier exporté du
portail (manifeste d'audit), ni une capture d'écran qui montre l'un de ces éléments. Décrivez le problème sans eux ; si
un détail est nécessaire, Pragmelis vous le demandera par votre interlocuteur habituel.

## Ce à quoi Pragmelis s'engage

- L'empreinte SHA-256 de chaque script est publiée dans le `catalog.json` de sa release ; elle est recalculée
  automatiquement avant la publication, puis vérifiée sur les fichiers téléchargeables.
- Pragmelis ne modifie jamais une version publiée : une correction donne une nouvelle version. Si un fichier téléchargé
  ne correspond pas à l'empreinte de son catalogue, ne l'exécutez pas et signalez-le.
- Chaque changement passe le contrôle automatique du dépôt, puis une relecture, avant d'être fusionné.

## Ce qui reste à votre charge

- Les scripts **ne sont pas signés** (pas de signature Authenticode). L'empreinte prouve que le fichier est celui
  publié ; elle ne dit pas qu'il convient à votre tenant. Si votre stratégie d'exécution exige des scripts signés
  (`AllSigned`), ces scripts ne s'exécuteront pas tels quels.
- Lire le `README.md` du dossier, simuler avec `-WhatIf`, puis décider d'exécuter : cette décision et ses effets sur
  votre tenant vous appartiennent. Les scripts sont fournis tels quels, sans garantie (licence MIT).
