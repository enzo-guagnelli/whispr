# Whispr

App de dictée vocale pour Mac. Tout tourne en local, gratuitement. Le mot d'ordre : hyper simple. La documentation est en français ; l'interface est en anglais, avec le moins de mots possible.

## Produit
- 3 onglets au plus : History, Meetings, Stats. Une roue dentée ouvre Settings (raccourci, mots, modèle). Pas de phrases d'explication dans la fenêtre.
- Réunions : transcription brute et notes propres, avec titre et date. Pas de réécriture des dictées ni des mails.
- Cohere Transcribe 2 Nano par défaut, Whisper Turbo au choix.
- Maintenir ou double appui, Échap annule. Le raccourci accepte une ou plusieurs touches pressées ensemble ; fn seule doit marcher.
- Rond de dictée : blanc, 44 points, avec un rond beige à l'intérieur (22 points au silence, 36 au plus) qui grandit avec la voix, et exactement 5 traits foncés de 2 points ; celui du milieu suit le plus la voix, tous se réduisent à des points au silence. Le tour blanc ne bouge jamais. Pendant la transcription, trois petits points qui sautent. Pas de durée.
- Fenêtre au style du site : Inter, blanc cassé, orange #ff5c00, boutons en relief, menu en haut.

## Technique
- Swift natif, macOS 14+. Le projet Xcode est généré par XcodeGen depuis `project.yml` : ne pas le versionner.
- Le code ne se compile que sur un Mac. Compiler et tester (`--selftest`) d'abord sur un vrai Mac ; `.github/workflows/build.yml` ne se lance qu'à la main. Monter `MARKETING_VERSION` dans `project.yml` à chaque version.
- Cohere n'accepte pas de liste de mots : `Corrector.swift` corrige le texte après la transcription.
- Dictée : `Microphone.swift` ouvre le micro du Mac par Core Audio, même avec des AirPods (ils mettent 1 à 2 s à écouter), et se replie sur le micro choisi dans macOS s'il manque ou si le capot est fermé. Pas de choix de micro dans Settings. Les réunions gardent le micro choisi dans macOS.
- Réunions : `MeetingRecorder.swift` mélange le micro et le son du Mac, coupe dans les silences et transcrit au fil de l'eau ; `Writer.swift` ne charge le modèle de texte que pour rédiger. Sans l'accord « Enregistrement audio du système », macOS donne du silence sans erreur.
- Le modèle Whisper doit être au format `.safetensors` ; la version `-q4` en `.npz` ne se charge pas.
- Les appels système lents (accord Micro, ouverture au démarrage) se font hors du fil principal, sinon la fenêtre saccade.
- Signature locale, sans compte développeur Apple. L'exigence de signature ne porte que sur l'identifiant `perso.whispr.mac`, pour garder les accords Micro et Accessibilité entre deux versions.
- Diffuser la version compilée par GitHub : une app compilée sur un Mac personnel garde le nom de la session dans ses chemins.
- Fenêtre d'installation du DMG : `dmg/reglages.py` (dmgbuild). Seulement les deux icônes, sans texte ni image de fond.
- Mises à jour : `Updater.swift` lit `version.json` (`{"version": "1.1", "sha256": "…"}`) sur le site, à côté de `Whispr.dmg`. Publier les deux ensemble, sinon l'installation est refusée. `WHISPR_UPDATES=file:///dossier/` permet d'essayer en local.
