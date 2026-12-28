<img src="docs/icone.png" width="96" alt="">

# Whispr

**Tu maintiens une touche, tu parles, et le texte s'écrit là où est ton curseur.**

Whispr est une app de dictée vocale pour Mac. Elle est gratuite et marche dans toutes les apps : mails, messages, notes, navigateur. La reconnaissance de la voix se fait entièrement sur le Mac : aucun compte, aucun abonnement, et la voix ne part pas sur Internet.

[**Télécharger pour Mac**](../../releases/latest/download/Whispr.dmg)

![La fenêtre de Whispr, page Historique](docs/historique.png)

## Installer

Il faut un Mac à puce Apple (M1 ou plus récent) avec macOS 14 ou plus.

1. Ouvre `Whispr.dmg` et glisse **Whispr** dans **Applications**.
2. Lance Whispr. macOS bloque la première ouverture, car l'app n'est pas vérifiée par Apple (cela demande un compte développeur payant). Va dans **Réglages Système › Confidentialité et sécurité**, puis clique sur **Ouvrir quand même**.
3. Dans Whispr, autorise le **Micro**, pour t'entendre, et l'**Accessibilité**, pour la touche et le collage.

Au premier lancement, Whispr télécharge son modèle de reconnaissance vocale (environ 0,6 Go). Ensuite, la dictée marche sans Internet.

## Utiliser

| Geste | Effet |
|---|---|
| Maintenir **⌘ droite** | Dicter une phrase ; elle s'écrit quand on relâche |
| Appuyer deux fois | Parler sans tenir la touche ; un appui de plus termine |
| **Échap** | Annuler |

La fenêtre a quatre pages :

- **Historique** : les dernières dictées, à copier ou à supprimer.
- **Raccourci** : la touche de dictée, ou plusieurs touches pressées ensemble.
- **Mots** : les noms propres et les mots rares que l'app doit corriger.
- **Modèle** : le choix entre deux modèles de reconnaissance vocale.

## Comment ça marche

1. Whispr enregistre le micro tant que la touche est tenue.
2. Un modèle d'intelligence artificielle, qui tourne sur la puce du Mac, transforme le son en texte. Il ajoute la ponctuation et enlève les « euh ».
3. L'app corrige les mots de la page Mots, même s'ils sont mal orthographiés mais se prononcent pareil.
4. Elle colle le texte au curseur, puis remet dans le presse-papiers ce qui s'y trouvait.

## Les choix

- **Tout en local.** Les services en ligne sont un peu plus précis, mais payants, et ils reçoivent la voix. Un modèle ouvert suffit pour dicter.
- **Un modèle léger par défaut.** Mesures sur un MacBook Pro M4 avec 16 Go de mémoire, pour une phrase de 4 secondes lue par une voix de synthèse :

  | Modèle | Temps | Mémoire au maximum |
  |---|---|---|
  | Cohere Transcribe 2 Nano (par défaut) | 0,1 à 0,3 s | 0,6 Go |
  | Whisper Large v3 Turbo | 0,8 s | 1,6 Go |

- **Une app Mac native**, en Swift, plutôt qu'une page web déguisée en app.
- **Peu de fonctions.** Pas de réécriture automatique ni de comptes rendus de réunion : seulement la dictée.

**Limites connues.** L'app n'a été essayée que sur un seul Mac. Le modèle peut se tromper sur des noms propres : la page Mots sert à ça.

## Comment elle a été faite

J'ai imaginé l'app, choisi ses fonctions et son apparence, puis je l'ai testée sur mon Mac. Le code a été écrit par [Claude Code](https://claude.com/claude-code), l'assistant de programmation d'Anthropic, à partir de mes demandes.

## Pour les développeurs

L'app est en SwiftUI et AppKit. Les modèles tournent avec [MLX](https://github.com/ml-explore/mlx-swift).

| Fichier | Rôle |
|---|---|
| `Dictation.swift` | Relie la touche, le micro, le modèle et le collage |
| `Hotkey.swift` | Détecte le raccourci dans toutes les apps |
| `Recorder.swift` | Enregistre le micro et mesure les fréquences de la voix |
| `Engine.swift` | Télécharge et fait tourner les modèles |
| `Corrector.swift` | Corrige les mots mal reconnus |
| `Views.swift`, `Overlay.swift` | La fenêtre et la barre de dictée |

Pour compiler, avec Xcode 26.4 ou plus :

```sh
brew install xcodegen
xcodegen generate
open Whispr.xcodeproj
```

Chaque envoi sur `main` compile l'app sur un Mac de GitHub, la teste, puis publie une nouvelle version.

## Crédits

| Élément | Licence |
|---|---|
| [Cohere Transcribe 2 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), [converti pour MLX](https://huggingface.co/nativ-community/cohere-transcribe-2.0-nano-8bit) | Apache 2.0 |
| [Whisper Large v3 Turbo](https://huggingface.co/openai/whisper-large-v3-turbo), d'OpenAI | MIT |
| [mlx-audio-swift](https://github.com/Blaizzy/mlx-audio-swift) et [mlx-swift](https://github.com/ml-explore/mlx-swift) | MIT |
| [swift-huggingface](https://github.com/huggingface/swift-huggingface) | Apache 2.0 |
| Police [Inter](https://rsms.me/inter/) | SIL Open Font License 1.1 |

Whispr n'est lié à aucune de ces organisations.
