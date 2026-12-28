# Whispr

App de dictée vocale pour Mac. Tout tourne en local, gratuitement. Le mot d'ordre : hyper simple. L'interface et la documentation sont en français.

## Produit
- 4 pages : Historique, Raccourci, Mots (vide au départ), Modèle. Pas de réunions, pas de réécriture par IA.
- Cohere Transcribe 2 Nano par défaut, Whisper Turbo au choix.
- Maintenir ou double appui, Échap annule. Le raccourci accepte une ou plusieurs touches pressées ensemble ; fn seule doit marcher.
- Barre de dictée : gris translucide avec flou, bouts ronds, environ 56 × 24, 9 traits de 2,5 points aux bouts bien ronds qui suivent les fréquences de la voix. Pas de durée.
- Fenêtre au style du site : Inter, blanc cassé, orange #ff5c00, boutons en relief, menu en haut.

## Technique
- Swift natif, macOS 14+. Le projet Xcode est généré par XcodeGen depuis `project.yml` : ne pas le versionner.
- Le code ne se compile que sur un Mac. `.github/workflows/build.yml` compile, teste (`--selftest`) et publie `Whispr.dmg`. Regrouper les changements : une compilation prend plusieurs minutes.
- Cohere n'accepte pas de liste de mots : `Corrector.swift` corrige le texte après la transcription.
- Le modèle Whisper doit être au format `.safetensors` ; la version `-q4` en `.npz` ne se charge pas.
- Les appels système lents (accord Micro, ouverture au démarrage) se font hors du fil principal, sinon la fenêtre saccade.
- Signature locale, sans compte développeur Apple. L'exigence de signature ne porte que sur l'identifiant `perso.whispr.mac`, pour garder les accords Micro et Accessibilité entre deux versions.
- Diffuser la version compilée par GitHub : une app compilée sur un Mac personnel garde le nom de la session dans ses chemins.
- Fenêtre d'installation du DMG : `dmg/reglages.py` (dmgbuild) et `dmg/fond.html`, dont `fond.png` et `fond@2x.png` sont les rendus. Après une retouche, refaire les deux images et vérifier dans le Finder que les noms tombent sur les pastilles orange.
