# Lecture vidéo persistante

Le lecteur unique vit au-dessus de la navigation, dans `VideoPlayerHost`.
Le grand lecteur réserve une zone avec `VideoPlayerSlot` ; le même lecteur
est déplacé vers la fenêtre flottante lorsqu’on ferme ou réduit la fiche.
Les boutons permettent de lire, mettre en pause, agrandir et fermer.
La position et la vitesse restent synchronisées avec `activeEpisodeProvider`.
L’ancienne capsule audio est masquée en mode vidéo pour éviter les doublons.

## Vidéos hébergées : MP4 et HLS

- Android : `MainActivity` active le PiP lorsque le lecteur hébergé joue.
  PiP automatique à partir d’Android 12 ; `onUserLeaveHint` sur Android 8–11.
  Les appareils sans PiP conservent la lecture audio en arrière-plan.
  `HostedVideoService` est un service de premier plan de type `mediaPlayback`.
  Il garde le processeur actif pendant la lecture et libère ce maintien à l’arrêt.
  Le lecteur `video_player` utilise `allowBackgroundPlayback: true`.
- iOS : la vue `BkoHostedVideo` utilise un `AVPlayerLayer` et un
  `AVPictureInPictureController` persistants. PiP automatique depuis la vue
  intégrée lorsque le système le permet, et bouton de lancement explicite.
  `AVAudioSession` utilise `.playback` / `.moviePlayback`.
  Sans PiP actif, seule la sortie visuelle est détachée en arrière-plan.
  `UIBackgroundModes` contenait déjà `audio`, et le conserve.

La lecture en arrière-plan concerne une application encore en cours
d’exécution. Elle ne garantit pas une lecture après arrêt forcé, suppression
du processus, redémarrage du téléphone ou retrait de la tâche Android.

## YouTube

Le lecteur iframe reste utilisé. Il peut être réduit à l’intérieur de l’app,
avec un espace vidéo d’au moins 200 px de haut. Il est mis en pause lorsque
l’application devient inactive ou passe en arrière-plan. Aucun lecteur
YouTube n’est envoyé au service Android ni à la vue AVPlayer iOS.
Une adresse YouTube sans identifiant valide affiche une erreur.

## Validation

Les tests de `hosted_video_player_test.dart` simulent le lecteur natif :
continuité en arrière-plan, conservation de la même instance pendant la
navigation, réduction, changement PiP, pause/reprise, fermeture et exclusion
d’une adresse YouTube invalide. Ils couvrent les trois thèmes et produisent
des aperçus dans `docs/video-player-previews/` ; la surface vidéo y est simulée.

Commandes :

```text
flutter analyze --no-pub lib/features/player lib/features/shell/app_shell.dart lib/app/bko_app.dart test/hosted_video_player_test.dart test/video_playback_harmony_test.dart
flutter test --no-pub test/hosted_video_player_test.dart test/video_playback_harmony_test.dart test/audio_living_navigation_test.dart
flutter build apk --debug --no-pub
```

Résultats du 4 décembre 2026 : 25 tests réussis ; analyse ciblée sans problème ;
analyse globale sans erreur ni avertissement, avec quatre informations déjà
présentes dans les écrans de notifications et d’équipe du studio.
Un APK Android de débogage a été généré.

À vérifier sur appareils : PiP Android par geste Accueil, retour dans l’app,
verrouillage de l’écran, lecture prolongée, interruptions audio ; compilation
Xcode et mêmes parcours sur iPhone/iPad. La compilation iOS et les parcours
sur téléphones ne sont pas validés par des tests Flutter sur Windows.

Références natives consultées :
[PiP Apple](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller),
[lecture en arrière-plan Apple](https://developer.apple.com/documentation/avfoundation/configuring-your-app-for-media-playback).
