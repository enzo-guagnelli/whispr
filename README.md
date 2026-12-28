# Whispr

Dictée vocale pour Mac, gratuite et sans Internet. Tu maintiens une touche, tu parles, le texte se colle au curseur.

## Installer

1. Télécharge `Whispr.dmg` depuis la [dernière version](../../releases/latest).
2. Ouvre-le et glisse **Whispr** dans **Applications**.
3. Lance Whispr. macOS le bloque la première fois, car l'app n'est pas signée par Apple : va dans **Réglages Système › Confidentialité et sécurité**, puis clique sur **Ouvrir quand même**.
4. Dans Whispr, autorise le **Micro** et l'**Accessibilité**.

Au premier lancement, Whispr télécharge son modèle. Ensuite, il marche hors ligne.

Il faut un Mac à puce Apple (M1 ou plus récent) sous macOS 14 ou plus.

## Utiliser

- **Maintenir** ⌘ droite : dicter une phrase.
- **Appuyer deux fois** : parler sans tenir la touche ; un appui de plus termine.
- **Échap** : annuler.

La touche se change dans la page Raccourci. On peut aussi y choisir plusieurs touches à presser ensemble.

## Modifier

Chaque envoi sur `main` compile l'app sur un Mac de GitHub, la teste et publie une nouvelle version.
Pour compiler sur son propre Mac : `brew install xcodegen`, `xcodegen generate`, puis ouvrir `Whispr.xcodeproj`.

## Site

La page de présentation est dans `site/` : un fichier HTML et ses images, sans compilation. Elle est prévue pour Vercel, avec `site` comme dossier racine (« Root Directory »).

Avec un compte Vercel gratuit et un dépôt privé, seuls les commits dont l'auteur est le propriétaire du compte sont mis en ligne. Il faut donc fusionner soi-même les demandes avec « Create a merge commit ».

La vraie démo au micro (`site/demo.js`, `site/demo-worker.js`) fait tourner Cohere Transcribe 2 Nano dans le navigateur. Elle n'a pas encore été essayée avec le vrai modèle : elle ne s'affiche qu'en ajoutant `?essai` à l'adresse. Sinon, la page montre une simulation.
