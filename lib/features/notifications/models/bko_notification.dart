import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';

/// Métadonnées visuelles et métier d'une catégorie de notification.
class NotificationCategoryMeta {
  final String label;
  final IconData icon;
  final Color color;
  final String defaultActionLabel;

  const NotificationCategoryMeta({
    required this.label,
    required this.icon,
    required this.color,
    required this.defaultActionLabel,
  });

  static NotificationCategoryMeta forType(BuildContext context, String rawType) {
    final type = rawType.trim().toUpperCase();
    final accent = BkoTheme.getAccent(context);
    final success = BkoTheme.getSuccess(context);
    final error = BkoTheme.getError(context);
    final neutral = BkoTheme.getTextSecondary(context);

    switch (type) {
      case 'NEW_EPISODE':
      case 'EPISODE_PUBLISHED':
      case 'EPISODE':
        return NotificationCategoryMeta(
          label: 'Nouvel épisode',
          icon: IconsaxPlusLinear.microphone_2,
          color: accent,
          defaultActionLabel: 'Écouter l’épisode',
        );
      case 'STUDIO_BOOKING':
      case 'BOOKING_CONFIRMED':
      case 'BOOKING_UPDATED':
      case 'BOOKING_REMINDER':
        return NotificationCategoryMeta(
          label: 'Réservation',
          icon: IconsaxPlusLinear.calendar_tick,
          color: type == 'BOOKING_CONFIRMED' ? success : accent,
          defaultActionLabel: 'Voir ma réservation',
        );
      case 'BOOKING_CANCELLED':
        return NotificationCategoryMeta(
          label: 'Réservation',
          icon: IconsaxPlusLinear.calendar_remove,
          color: error,
          defaultActionLabel: 'Voir mes réservations',
        );
      case 'TEAM_MEMBER_ADDED':
      case 'TEAM_INVITATION':
        return NotificationCategoryMeta(
          label: 'Équipe Studio',
          icon: IconsaxPlusLinear.people,
          color: accent,
          defaultActionLabel: 'Ouvrir l’émission',
        );
      case 'CREATOR_APPROVED':
      case 'EPISODE_APPROVED':
      case 'CLAIM_APPROVED':
        return NotificationCategoryMeta(
          label: 'Studio',
          icon: IconsaxPlusLinear.tick_circle,
          color: success,
          defaultActionLabel: 'Ouvrir le Studio',
        );
      case 'EPISODE_REJECTED':
      case 'CLAIM_REJECTED':
      case 'MODERATION':
        return NotificationCategoryMeta(
          label: 'Modération',
          icon: IconsaxPlusLinear.warning_2,
          color: error,
          defaultActionLabel: 'Consulter',
        );
      case 'STUDIO':
      case 'RSS_SYNC':
      case 'YOUTUBE_SYNC':
        return NotificationCategoryMeta(
          label: 'Studio',
          icon: IconsaxPlusLinear.video_play,
          color: accent,
          defaultActionLabel: 'Ouvrir le Studio',
        );
      case 'FAVORITE':
      case 'LIKE':
      case 'FOLLOW':
        return NotificationCategoryMeta(
          label: 'Activité',
          icon: IconsaxPlusLinear.heart,
          color: accent,
          defaultActionLabel: 'Voir',
        );
      case 'COMMENT':
      case 'COMMENT_REPLY':
        return NotificationCategoryMeta(
          label: 'Commentaire',
          icon: IconsaxPlusLinear.message_text,
          color: accent,
          defaultActionLabel: 'Lire le commentaire',
        );
      case 'PLAYLIST':
        return NotificationCategoryMeta(
          label: 'Playlist',
          icon: IconsaxPlusLinear.music_playlist,
          color: accent,
          defaultActionLabel: 'Ouvrir la playlist',
        );
      case 'SUPPORT':
      case 'SUPPORT_TICKET':
      case 'TICKET_REPLY':
        return NotificationCategoryMeta(
          label: 'Assistance',
          icon: IconsaxPlusLinear.message_question,
          color: accent,
          defaultActionLabel: 'Voir le ticket',
        );
      case 'CAMPAIGN':
      case 'PROMOTION':
      case 'HIGHLIGHT':
        return NotificationCategoryMeta(
          label: 'Découverte',
          icon: IconsaxPlusLinear.notification_bing,
          color: accent,
          defaultActionLabel: 'Découvrir',
        );
      case 'SYSTEM':
      default:
        return NotificationCategoryMeta(
          label: 'Information',
          icon: IconsaxPlusLinear.notification,
          color: neutral,
          defaultActionLabel: 'Ouvrir',
        );
    }
  }
}

/// Modèle de notification pour l'application Bamako Podcast.
/// Compatible avec { id, type, title, body, link, actionUrl, readAt, isRead, metadata, createdAt }.
class BkoNotification {
  final String id;
  final String type;
  final String title;
  final String? body;
  final String? link;
  final String? actionUrl;
  final String? actionLabel;
  final Map<String, dynamic>? metadata;
  final DateTime? readAt;
  final DateTime createdAt;

  const BkoNotification({
    required this.id,
    required this.type,
    required this.title,
    this.body,
    this.link,
    this.actionUrl,
    this.actionLabel,
    this.metadata,
    this.readAt,
    required this.createdAt,
  });

  /// Une notification est lue dès que [readAt] est renseigné côté serveur.
  bool get isRead => readAt != null;

  /// Lien principal vers la ressource (privilégie `actionUrl` puis `link`).
  String? get targetUrl {
    final a = actionUrl?.trim();
    if (a != null && a.isNotEmpty) return a;
    final l = link?.trim();
    if (l != null && l.isNotEmpty) return l;
    return null;
  }

  factory BkoNotification.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final title = json['title']?.toString() ?? '';

    if (id.isEmpty) {
      throw const FormatException('Champ "id" manquant dans la notification.');
    }
    if (title.isEmpty) {
      throw const FormatException('Champ "title" manquant dans la notification.');
    }

    DateTime parsedCreatedAt;
    final rawCreatedAt = json['createdAt'];
    if (rawCreatedAt != null && rawCreatedAt.toString().trim().isNotEmpty) {
      parsedCreatedAt =
          DateTime.tryParse(rawCreatedAt.toString()) ?? DateTime.now();
    } else {
      parsedCreatedAt = DateTime.now();
    }

    DateTime? parsedReadAt;
    final rawReadAt = json['readAt'];
    if (rawReadAt != null && rawReadAt.toString().trim().isNotEmpty) {
      parsedReadAt = DateTime.tryParse(rawReadAt.toString());
    } else if (json['isRead'] == true || json['read'] == true) {
      parsedReadAt = parsedCreatedAt;
    }

    final metadataMap = json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'] as Map)
        : (json['data'] is Map
            ? Map<String, dynamic>.from(json['data'] as Map)
            : null);

    final parsedType = json['type']?.toString() ??
        json['category']?.toString() ??
        'GENERIC';

    final rawActionUrl = json['actionUrl']?.toString() ??
        metadataMap?['actionUrl']?.toString();
    final rawLink = json['link']?.toString() ??
        json['route']?.toString() ??
        json['url']?.toString() ??
        metadataMap?['link']?.toString() ??
        metadataMap?['route']?.toString() ??
        rawActionUrl;

    String? parsedActionLabel = json['actionLabel']?.toString() ??
        metadataMap?['actionLabel']?.toString();
    if (parsedActionLabel == null &&
        (parsedType == 'TEAM_MEMBER_ADDED' ||
            (rawLink != null && rawLink.contains('/studio/podcasts')))) {
      parsedActionLabel = 'Ouvrir l’émission';
    }

    return BkoNotification(
      id: id,
      type: parsedType,
      title: title,
      body: json['body']?.toString() ?? json['message']?.toString(),
      link: rawLink,
      actionUrl: rawActionUrl ?? rawLink,
      actionLabel: parsedActionLabel,
      metadata: metadataMap,
      readAt: parsedReadAt,
      createdAt: parsedCreatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'title': title,
      'body': body,
      'link': link,
      'actionUrl': actionUrl,
      'actionLabel': actionLabel,
      if (metadata != null) 'metadata': metadata,
      'readAt': readAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
    };
  }

  BkoNotification copyWith({
    String? id,
    String? type,
    String? title,
    String? body,
    String? link,
    String? actionUrl,
    String? actionLabel,
    Map<String, dynamic>? metadata,
    DateTime? readAt,
    DateTime? createdAt,
  }) {
    return BkoNotification(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      body: body ?? this.body,
      link: link ?? this.link,
      actionUrl: actionUrl ?? this.actionUrl,
      actionLabel: actionLabel ?? this.actionLabel,
      metadata: metadata ?? this.metadata,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Contrat réel renvoyé par l'endpoint /me/notifications :
/// { items: BkoNotification[], unread: int }
class NotificationListResponse {
  final List<BkoNotification> items;
  final int unread;

  const NotificationListResponse({
    required this.items,
    required this.unread,
  });

  factory NotificationListResponse.fromResponse(dynamic data) {
    if (data is! Map) {
      throw const FormatException(
        'Réponse invalide du serveur pour les notifications.',
      );
    }

    final rawItems = data['items'];
    if (rawItems is! List) {
      throw const FormatException(
        'Format de liste de notifications invalide (champ "items" manquant).',
      );
    }

    final items = <BkoNotification>[];
    for (final raw in rawItems) {
      if (raw is Map<String, dynamic>) {
        items.add(BkoNotification.fromJson(raw));
      } else if (raw is Map) {
        items.add(BkoNotification.fromJson(Map<String, dynamic>.from(raw)));
      } else {
        throw const FormatException('Élément de notification non analysable.');
      }
    }

    final unreadCount =
        data['unread'] ?? data['unreadCount'] ?? data['count'];
    final unread = unreadCount is num
        ? unreadCount.toInt()
        : items.where((n) => !n.isRead).length;

    return NotificationListResponse(
      items: items,
      unread: unread,
    );
  }
}
