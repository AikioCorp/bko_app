import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraction de [InAppReview] pour permettre les tests unitaires sans canal natif.
abstract class AppReviewClient {
  Future<bool> isAvailable();
  Future<void> requestReview();
  Future<void> openStoreListing({String? appStoreId});
}

class InAppReviewClient implements AppReviewClient {
  const InAppReviewClient();

  @override
  Future<bool> isAvailable() => InAppReview.instance.isAvailable();

  @override
  Future<void> requestReview() => InAppReview.instance.requestReview();

  @override
  Future<void> openStoreListing({String? appStoreId}) {
    final normalizedId = appStoreId?.trim();
    return InAppReview.instance.openStoreListing(
      appStoreId: (normalizedId != null && normalizedId.isNotEmpty)
          ? normalizedId
          : null,
    );
  }
}

/// Service dédié à la demande de note officielle (App Store & Google Play).
///
/// Règles de déclenchement automatique :
/// - Au moins [completedListensThreshold] (3) écoutes terminées OU
///   [followedShowsThreshold] (2) émissions suivies.
/// - Aucune lecture audio/vidéo activement en cours au moment de la demande
///   (ou juste à la fin d'une écoute).
/// - Au moins [reviewCooldown] (90 jours) depuis la dernière demande.
/// - Erreurs toujours capturées silencieusement (émulateur, desktop, hors-ligne).
class AppReviewService {
  AppReviewService({
    AppReviewClient? client,
    Future<SharedPreferences> Function()? prefsProvider,
    DateTime Function()? clock,
    String? appStoreId,
    TargetPlatform? platformOverride,
  })  : _client = client ?? const InAppReviewClient(),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now,
        _appStoreId = (appStoreId ?? defaultAppStoreId).trim(),
        _platformOverride = platformOverride;

  static final AppReviewService instance = AppReviewService();

  static const int completedListensThreshold = 3;
  static const int followedShowsThreshold = 2;
  static const Duration reviewCooldown = Duration(days: 90);

  static const String completedListensKey = 'bko_review_completed_listens';
  static const String followedShowsKey = 'bko_review_followed_shows';
  static const String lastPromptedAtKey = 'bko_review_last_prompted_at_ms';

  /// Identifiant numérique officiel App Store iOS de Bamako Podcast.
  static const String officialAppStoreId = '6836292011';

  /// URL officielle App Store iOS de Bamako Podcast.
  static const String officialAppStoreUrl =
      'https://apps.apple.com/app/bamako-podcast/id6836292011';

  /// Identifiant numérique App Store iOS configurable via `--dart-define=BKO_APP_STORE_ID=...`.
  static const String defaultAppStoreId = String.fromEnvironment(
    'BKO_APP_STORE_ID',
    defaultValue: officialAppStoreId,
  );

  final AppReviewClient _client;
  final Future<SharedPreferences> Function() _prefsProvider;
  final DateTime Function() _clock;
  final String _appStoreId;
  final TargetPlatform? _platformOverride;

  /// Enregistre une écoute terminée et déclenche la demande de note si les conditions sont réunies.
  /// Retourne `true` si la demande officielle a été déclenchée.
  Future<bool> recordCompletedListen({bool isPlaybackActive = false}) async {
    try {
      final prefs = await _prefsProvider();
      final nextCount = (prefs.getInt(completedListensKey) ?? 0) + 1;
      await prefs.setInt(completedListensKey, nextCount);
      return await maybeRequestReview(isPlaybackActive: isPlaybackActive);
    } catch (e) {
      debugPrint('[AppReviewService] recordCompletedListen ignored error: $e');
      return false;
    }
  }

  /// Enregistre un abonnement à une émission et déclenche la demande de note si les conditions sont réunies.
  /// Retourne `true` si la demande officielle a été déclenchée.
  Future<bool> recordShowFollowed({bool isPlaybackActive = false}) async {
    try {
      final prefs = await _prefsProvider();
      final nextCount = (prefs.getInt(followedShowsKey) ?? 0) + 1;
      await prefs.setInt(followedShowsKey, nextCount);
      return await maybeRequestReview(isPlaybackActive: isPlaybackActive);
    } catch (e) {
      debugPrint('[AppReviewService] recordShowFollowed ignored error: $e');
      return false;
    }
  }

  /// Vérifie les seuils, le cooldown de 90 jours et l'absence de lecture active avant
  /// d'afficher la fenêtre officielle de notation.
  Future<bool> maybeRequestReview({required bool isPlaybackActive}) async {
    if (isPlaybackActive) {
      return false;
    }

    try {
      final prefs = await _prefsProvider();
      final completedListens = prefs.getInt(completedListensKey) ?? 0;
      final followedShows = prefs.getInt(followedShowsKey) ?? 0;

      final reachedThreshold = completedListens >= completedListensThreshold ||
          followedShows >= followedShowsThreshold;
      if (!reachedThreshold) {
        return false;
      }

      final now = _clock();
      final lastPromptMs = prefs.getInt(lastPromptedAtKey);
      if (lastPromptMs != null) {
        final lastPrompt = DateTime.fromMillisecondsSinceEpoch(lastPromptMs);
        if (now.difference(lastPrompt) < reviewCooldown) {
          return false;
        }
      }

      final available = await _client.isAvailable();
      if (!available) {
        return false;
      }

      await _client.requestReview();
      await prefs.setInt(lastPromptedAtKey, now.millisecondsSinceEpoch);
      return true;
    } catch (e) {
      debugPrint('[AppReviewService] maybeRequestReview ignored error: $e');
      return false;
    }
  }

  /// Action manuelle depuis Profil / Paramètres (« Noter Bamako Podcast »).
  /// Ouvre la fiche store (`openStoreListing`) si possible (avec `appStoreId` sur iOS/macOS),
  /// sinon bascule sur `requestReview()`. Ne lève jamais d'exception.
  Future<bool> openStoreListingOrReview({String? appStoreId}) async {
    final resolvedStoreId = (appStoreId ?? _appStoreId).trim();
    final platform = _platformOverride ?? defaultTargetPlatform;
    final requiresAppStoreId =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    final canOpenStoreListing = !kIsWeb &&
        (platform == TargetPlatform.android ||
            (requiresAppStoreId && resolvedStoreId.isNotEmpty));

    if (canOpenStoreListing) {
      try {
        await _client.openStoreListing(
          appStoreId: resolvedStoreId.isNotEmpty ? resolvedStoreId : null,
        );
        return true;
      } catch (e) {
        debugPrint('[AppReviewService] openStoreListing fallback: $e');
      }
    }

    try {
      final available = await _client.isAvailable();
      if (!available) {
        return false;
      }
      await _client.requestReview();
      final prefs = await _prefsProvider();
      await prefs.setInt(lastPromptedAtKey, _clock().millisecondsSinceEpoch);
      return true;
    } catch (e) {
      debugPrint('[AppReviewService] openStoreListingOrReview ignored error: $e');
      return false;
    }
  }
}

final appReviewServiceProvider = Provider<AppReviewService>((ref) {
  return AppReviewService.instance;
});
