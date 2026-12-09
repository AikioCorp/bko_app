import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../../core/widgets/bko_toast.dart';
import '../../auth/auth_controller.dart';
import '../models/bko_notification.dart';

/// Gestionnaire unifié et sécurisé des destinations de notifications (in-app & push FCM).
class NotificationDestinationHandler {
  /// Destination mise en attente lors d'un démarrage à froid (cold start) depuis un push.
  static String? _pendingDestination;

  static void setPendingDestination(String? raw) {
    final normalized = normalizeDestination(raw);
    if (normalized != null && normalized.isNotEmpty) {
      _pendingDestination = normalized;
    }
  }

  static String? get pendingDestination => _pendingDestination;

  static void clearPendingDestination() {
    _pendingDestination = null;
  }

  /// Consomme et navigue vers la destination en attente dès que le routeur et la session sont initialisés.
  static Future<bool> consumePending(
    BuildContext context, {
    WidgetRef? ref,
  }) async {
    final dest = _pendingDestination;
    if (dest == null) return false;
    _pendingDestination = null;
    if (dest == '/' || dest.isEmpty) return true;
    return navigate(context, dest, ref: ref);
  }

  /// Résout la meilleure destination pour un objet [BkoNotification] (`actionUrl`, `link`, ou fallback `type` + `metadata`).
  static String? resolveForNotification(BkoNotification notif) {
    return resolveFromPayload(
      actionUrl: notif.actionUrl,
      link: notif.link,
      type: notif.type,
      metadata: notif.metadata,
    );
  }

  /// Résout une route interne à partir des champs d'une notification ou d'un payload FCM (`data`).
  static String? resolveFromPayload({
    String? actionUrl,
    String? link,
    String? route,
    String? url,
    String? path,
    String? type,
    Map<String, dynamic>? metadata,
  }) {
    final candidates = <String?>[
      actionUrl,
      link,
      route,
      url,
      path,
      metadata?['actionUrl']?.toString(),
      metadata?['link']?.toString(),
      metadata?['route']?.toString(),
      metadata?['url']?.toString(),
      metadata?['path']?.toString(),
    ];

    for (final raw in candidates) {
      final normalized = normalizeDestination(raw);
      if (normalized != null && isValidRoute(normalized)) {
        return normalized;
      }
    }

    // Fallback basé sur metadata & type lorsque le lien explicite est absent
    final podcastSlug = metadata?['podcastSlug']?.toString().trim();
    final episodeSlug = metadata?['episodeSlug']?.toString().trim();
    final podcastId = metadata?['podcastId']?.toString().trim();
    final playlistId = metadata?['playlistId']?.toString().trim();

    if (podcastSlug != null &&
        podcastSlug.isNotEmpty &&
        episodeSlug != null &&
        episodeSlug.isNotEmpty) {
      return '/podcasts/${Uri.encodeComponent(podcastSlug)}/episodes/${Uri.encodeComponent(episodeSlug)}';
    }
    if (podcastSlug != null && podcastSlug.isNotEmpty) {
      return '/podcasts/${Uri.encodeComponent(podcastSlug)}';
    }
    if (playlistId != null && playlistId.isNotEmpty) {
      return '/playlists/${Uri.encodeComponent(playlistId)}';
    }

    final normalizedType = (type ?? metadata?['type']?.toString() ?? '')
        .trim()
        .toUpperCase();

    switch (normalizedType) {
      case 'TEAM_MEMBER_ADDED':
      case 'TEAM_INVITATION':
      case 'RSS_SYNC':
      case 'YOUTUBE_SYNC':
        if (podcastId != null && podcastId.isNotEmpty) {
          return '/studio/podcasts/${Uri.encodeComponent(podcastId)}';
        }
        return '/studio';
      case 'STUDIO_BOOKING':
      case 'BOOKING_CONFIRMED':
      case 'BOOKING_UPDATED':
      case 'BOOKING_CANCELLED':
      case 'BOOKING_REMINDER':
        return '/studio-tarifs';
      case 'STUDIO':
      case 'CREATOR_APPROVED':
      case 'EPISODE_APPROVED':
      case 'EPISODE_REJECTED':
        if (podcastId != null && podcastId.isNotEmpty) {
          return '/studio/podcasts/${Uri.encodeComponent(podcastId)}';
        }
        return '/studio';
      case 'CLAIM_APPROVED':
      case 'CLAIM_REJECTED':
        return '/studio/claims';
      case 'SUPPORT':
      case 'SUPPORT_TICKET':
      case 'TICKET_REPLY':
        return '/support';
      case 'CAMPAIGN':
      case 'PROMOTION':
      case 'HIGHLIGHT':
        return '/explore';
      default:
        return null;
    }
  }

  /// Normalise les liens serveur (web ou mobile) en chemin interne Flutter propre.
  static String? normalizeDestination(String? raw) {
    if (raw == null) return null;
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // URL absolue (ex. https://bamakopodcast.studio/podcasts/slug)
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.path.isNotEmpty) {
        trimmed = uri.path + (uri.hasQuery ? '?${uri.query}' : '');
      }
    }

    // Assurer le slash initial
    if (!trimmed.startsWith('/')) {
      trimmed = '/$trimmed';
    }

    // Nettoyer les doubles slashes initiaux
    while (trimmed.startsWith('//')) {
      trimmed = trimmed.substring(1);
    }

    // Retirer un éventuel préfixe /api/v1
    if (trimmed.startsWith('/api/v1/')) {
      trimmed = trimmed.substring('/api/v1'.length);
    }

    // Harmoniser les alias web -> mobile
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final p = uri.path;
      final q = uri.hasQuery ? '?${uri.query}' : '';

      if (p == '/studio/bookings' ||
          p == '/studio/booking' ||
          p == '/bookings' ||
          p == '/tarifs' ||
          p == '/studio/tarifs') {
        return '/studio-tarifs$q';
      }
      if (p == '/creator' || p == '/creator/dashboard') {
        return '/studio$q';
      }
      if (p.startsWith('/creator/podcasts/')) {
        return '${p.replaceFirst('/creator/podcasts/', '/studio/podcasts/')}$q';
      }
      if (p.startsWith('/shows/')) {
        return '${p.replaceFirst('/shows/', '/podcasts/')}$q';
      }
      if (p == '/me/notifications') {
        return '/notifications$q';
      }
    }

    return trimmed;
  }

  /// Vérifie si une destination interne est autorisée et correspond à un écran Flutter.
  static bool isValidRoute(String path) {
    final uri = Uri.tryParse(path);
    if (uri == null) return false;
    final basePath = uri.path;

    // Motifs de routes supportées dans app_router.dart
    if (basePath == '/' ||
        basePath == '/explore' ||
        basePath == '/library' ||
        basePath == '/favorites' ||
        basePath == '/profile' ||
        basePath == '/profile/edit' ||
        basePath == '/account' ||
        basePath == '/downloads' ||
        basePath == '/notifications' ||
        basePath == '/become-creator' ||
        basePath == '/taste-onboarding' ||
        basePath == '/studio-tarifs' ||
        basePath == '/support' ||
        basePath == '/admin' ||
        basePath == '/admin/users' ||
        basePath == '/studio') {
      return true;
    }

    if (basePath.startsWith('/podcasts/') ||
        basePath.startsWith('/episodes/') ||
        basePath.startsWith('/explore/') ||
        basePath.startsWith('/playlists/') ||
        basePath.startsWith('/settings/') ||
        basePath.startsWith('/studio/') ||
        basePath.startsWith('/discovery')) {
      return true;
    }

    return false;
  }

  static bool _requiresStudioAccess(String basePath) {
    return basePath == '/studio' || basePath.startsWith('/studio/');
  }

  /// Navigue vers la destination avec validation, retour haptique et gestion des accès.
  static Future<bool> navigate(
    BuildContext context,
    String? rawDestination, {
    WidgetRef? ref,
  }) async {
    final path = normalizeDestination(rawDestination);
    if (path == null) {
      return false;
    }

    if (!isValidRoute(path)) {
      if (context.mounted) {
        _showFeedback(
          context,
          "Le lien de cette notification n'est pas pris en charge.",
        );
      }
      return false;
    }

    final uri = Uri.tryParse(path);
    final basePath = uri?.path ?? path;

    // Contrôle d'accès au Studio créateur (/studio et /studio/..., hors /studio-tarifs public)
    if (_requiresStudioAccess(basePath)) {
      AuthState? authState;
      AuthNotifier? authNotifier;

      if (ref != null) {
        authState = ref.read(authProvider);
        authNotifier = ref.read(authProvider.notifier);
      } else {
        try {
          final container = ProviderScope.containerOf(context, listen: false);
          authState = container.read(authProvider);
          authNotifier = container.read(authProvider.notifier);
        } catch (_) {}
      }

      var canAccessStudio = authState?.canAccessStudio ?? false;
      if (!canAccessStudio && authNotifier != null) {
        await authNotifier.fetchMe();
        if (ref != null) {
          canAccessStudio = ref.read(authProvider).canAccessStudio;
        } else if (context.mounted) {
          try {
            canAccessStudio = ProviderScope.containerOf(context, listen: false)
                .read(authProvider)
                .canAccessStudio;
          } catch (_) {}
        }
      }

      if (!canAccessStudio) {
        final feedbackCtx = rootNavigatorKey.currentContext;
        if (feedbackCtx != null && feedbackCtx.mounted) {
          _showFeedback(
            feedbackCtx,
            "Cet espace requiert un profil créateur, collaborateur ou administrateur.",
          );
        }
        return false;
      }
    }

    BkoHaptics.light();

    try {
      final navContext = rootNavigatorKey.currentContext;
      if (navContext != null && navContext.mounted) {
        final currentLoc = GoRouter.of(navContext)
            .routerDelegate
            .currentConfiguration
            .uri
            .toString();
        if (currentLoc == path) {
          return true;
        }
      }

      if (context.mounted) {
        context.go(path);
      } else {
        appRouter.go(path);
      }
      return true;
    } catch (_) {
      final feedbackCtx = rootNavigatorKey.currentContext;
      if (feedbackCtx != null && feedbackCtx.mounted) {
        _showFeedback(
          feedbackCtx,
          "Ce contenu n'est plus accessible ou a été supprimé.",
        );
      }
      return false;
    }
  }

  static void _showFeedback(BuildContext context, String message) {
    BkoToast.showInfo(
      context,
      title: 'Contenu inaccessible',
      message: message,
    );
  }
}
