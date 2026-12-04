# Cartes de l’accueil — 4 décembre 2026

Toutes les cartes utilisent des proportions plus compactes et des surfaces douces : Reprendre sans cadre, pochettes de 144 px aux coins de 18 px, progression fine, boutons Play de 32 px dans une zone de 48 px ; Pour toi horizontal avec coins de 20 px ; carrousels sans fond ajouté, titre et métadonnées ; Derniers épisodes avec pochettes de 56 px, Play rond et séparateurs discrets. Le bloc Studio a également été allégé. Les options des lignes et de Reprendre restent accessibles par appui long.

Fichiers modifiés pour cette demande :
- lib/features/home/home_screen.dart
- lib/features/home/widgets/hero_banner_slider.dart
- lib/features/home/widgets/episode_list_item.dart
- test/home_redesign_test.dart

Les modifications déjà présentes dans le dossier avant cette demande ont été conservées.

## Vérification

- Tests ciblés accueil, en-tête, tiroir et lecteur : 23/23 réussis (`home-test-run.log`).
- Accueil : six variantes, trois thèmes × texte normal/agrandi à 360 px. Vérification du défilement jusqu’aux derniers épisodes, des filtres et des raccourcis. Fixtures enrichies avec Tendances et Vidéos.
- `flutter analyze` : zéro erreur, une alerte d’import inutilisé et quatre conseils hors accueil. Le processus retourne un code non nul pour ces cinq signalements (`home-analyze.log`).
- Suite complète : 85 réussites, deux échecs hors accueil, confirmés dans une exécution séparée (`all-tests.log`, `other-tests-recheck.log`). Studio : assertion TextPainter dans create_episode_screen.dart:790. Onboarding : débordement de 18 px dans onboarding_screen.dart:195 et pumpAndSettle expiré. Ces écrans n’ont pas été modifiés pour cette demande.
- Vérificateur de règles mobile exécuté : ses 35 erreurs portent sur les autres écrans et feuilles du dossier home ; les avertissements de style restent détaillés dans home-design-rules.log.
- `git diff --check` réussi.

## Captures

Captures de widgets mises à jour et inspectées, avec données de démonstration et pochettes de remplacement, sans validation sur téléphone réel :
- home-light.png, home-dark.png, home-amoled.png
- home-light-details.png, home-dark-details.png, home-amoled-details.png

Tous les fichiers sont dans C:\Dev\Projet\bamako-Podcast\Bko_app\docs\design.
