# Whispr

App de dictée vocale pour le Mac d'Enzo (MacBook Pro M4, 16 Go). Tout tourne en local, gratuitement. Le mot d'ordre : hyper simple. Écrire l'interface et les réponses en français.

## Décisions d'Enzo
- Nom affiché : Whispr, comme le dépôt GitHub.
- 4 pages : Historique, Raccourci, Mots (vide au départ), Modèle. Pas de réunions ni de rendez-vous.
- Cohere Transcribe 2 Nano par défaut, Whisper Turbo au choix. Pas de réécriture par IA dans la première version.
- Maintenir ou double appui, Échap annule, barre en bas de l'écran qui suit les fréquences de la voix.
- Barre : gris translucide avec flou, bouts ronds, environ 56 × 24, 9 traits de 2,5 points aux bouts bien ronds. Pas de durée ni de coins carrés, Enzo les a rejetés.
- Le raccourci accepte une ou plusieurs touches pressées ensemble ; fn seule doit marcher.
- Logo W blanc sur noir, sans autre couleur.
- Fenêtre : même style que le site (Inter, blanc cassé, orange #ff5c00, boutons en relief), menu en haut. Enzo la trouvait trop « Apple » avec une barre latérale.

## À savoir
- Swift natif, macOS 14+. Le projet Xcode est généré par XcodeGen depuis `project.yml` : ne pas le versionner.
- Le code ne se compile que sur un Mac. `.github/workflows/build.yml` compile, teste (`--selftest`) et publie `Whispr.dmg`. Les minutes Mac de GitHub sont limitées : regrouper les changements.
- Cohere n'accepte pas de liste de mots : `Corrector.swift` corrige le texte après la transcription.
- Le modèle Whisper doit être au format `.safetensors` ; la version `-q4` en `.npz` ne se charge pas.
- Signature locale, sans compte développeur Apple. L'exigence de signature ne porte que sur l'identifiant `perso.whispr.mac`, pour garder les accords Micro et Accessibilité entre deux versions.
- Une app compilée sur le Mac d'Enzo contient son nom de session dans des chemins `/Users/…`. Avant toute diffusion, le remplacer dans l'exécutable par des « x » de même longueur, re-signer, puis vérifier qu'il reste 0 occurrence. Les versions compilées par GitHub n'ont pas ce problème.
