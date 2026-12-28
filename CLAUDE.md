# Whispr

App de dictée vocale pour le Mac d'Enzo (MacBook Pro M4, 16 Go). Tout tourne en local, gratuitement. Le mot d'ordre : hyper simple. Écrire l'interface et les réponses en français.

## Décisions d'Enzo
- Nom affiché : Whispr, comme le dépôt GitHub.
- 4 pages : Historique, Raccourci, Mots (vide au départ), Modèle. Pas de réunions ni de rendez-vous.
- Cohere Transcribe 2 Nano par défaut, Whisper Turbo au choix. Pas de réécriture par IA dans la première version.
- Maintenir ou double appui, Échap annule, barre en bas de l'écran qui suit les fréquences de la voix.
- Barre volontairement minuscule : environ 62 × 18, coins de 5, 9 traits de 1,5 point, puis la durée de la dictée.
- Le raccourci accepte une ou plusieurs touches pressées ensemble ; fn seule doit marcher.
- Logo W blanc sur noir, sans autre couleur.

## À savoir
- Swift natif, macOS 14+. Le projet Xcode est généré par XcodeGen depuis `project.yml` : ne pas le versionner.
- Le code ne se compile que sur un Mac. `.github/workflows/build.yml` compile, teste (`--selftest`) et publie `Whispr.dmg`. Les minutes Mac de GitHub sont limitées : regrouper les changements.
- Cohere n'accepte pas de liste de mots : `Corrector.swift` corrige le texte après la transcription.
- Le modèle Whisper doit être au format `.safetensors` ; la version `-q4` en `.npz` ne se charge pas.
- Signature locale, sans compte développeur Apple. L'exigence de signature ne porte que sur l'identifiant `perso.whispr.mac`, pour garder les accords Micro et Accessibilité entre deux versions.
