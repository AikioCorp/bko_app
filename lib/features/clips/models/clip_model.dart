import '../../../core/network/bko_api.dart';
import '../../../core/utils/html_entity_decoder.dart';
import '../../../core/utils/youtube_url_parser.dart';

enum ClipSourceType {
  youtubeShort,
  uploadedVideo;

  static ClipSourceType fromApi(dynamic raw) {
    final value = raw?.toString().trim().toUpperCase();
    if (value == 'UPLOADED_VIDEO') {
      return ClipSourceType.uploadedVideo;
    }
    return ClipSourceType.youtubeShort;
  }

  String toApiValue() {
    switch (this) {
      case ClipSourceType.youtubeShort:
        return 'YOUTUBE_SHORT';
      case ClipSourceType.uploadedVideo:
        return 'UPLOADED_VIDEO';
    }
  }
}

class ClipPodcastRef {
  final String id;
  final String slug;
  final String name;
  final String? cover;

  const ClipPodcastRef({
    required this.id,
    required this.slug,
    required this.name,
    this.cover,
  });

  factory ClipPodcastRef.fromJson(Map<String, dynamic> json) {
    return ClipPodcastRef(
      id: '${json['id'] ?? ''}'.trim(),
      slug: '${json['slug'] ?? ''}'.trim(),
      name: decodeHtmlEntities(json['name'], fallback: 'Émission'),
      cover: BkoApi.sanitizeMediaUrl(json['cover'] ?? json['imageUrl']),
    );
  }
}

class ClipEpisodeRef {
  final String id;
  final String slug;
  final String title;
  final int? durationSeconds;
  final String? audioUrl;
  final String? cover;

  const ClipEpisodeRef({
    required this.id,
    required this.slug,
    required this.title,
    this.durationSeconds,
    this.audioUrl,
    this.cover,
  });

  factory ClipEpisodeRef.fromJson(Map<String, dynamic> json) {
    return ClipEpisodeRef(
      id: '${json['id'] ?? ''}'.trim(),
      slug: '${json['slug'] ?? ''}'.trim(),
      title: decodeHtmlEntities(json['title'], fallback: 'Épisode'),
      durationSeconds: _parseIntOrNull(json['durationSeconds']),
      audioUrl: BkoApi.sanitizeMediaUrl(json['audioUrl']),
      cover: BkoApi.sanitizeMediaUrl(json['cover'] ?? json['imageUrl']),
    );
  }
}

class ClipModel {
  final String id;
  final String title;
  final String? description;
  final ClipSourceType sourceType;
  final String? youtubeVideoId;
  final String? videoUrl;
  final String? thumbnailUrl;
  final int? durationSeconds;
  final int viewsCount;
  final int likesCount;
  final int commentsCount;
  final bool liked;
  final bool isFeatured;
  final DateTime? publishedAt;
  final ClipPodcastRef? podcast;
  final ClipEpisodeRef? episode;

  const ClipModel({
    required this.id,
    required this.title,
    this.description,
    required this.sourceType,
    this.youtubeVideoId,
    this.videoUrl,
    this.thumbnailUrl,
    this.durationSeconds,
    this.viewsCount = 0,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.liked = false,
    this.isFeatured = false,
    this.publishedAt,
    this.podcast,
    this.episode,
  });

  factory ClipModel.fromJson(Map<String, dynamic> json) {
    final podcastRaw = json['podcast'];
    final episodeRaw = json['episode'];
    final rawDesc = json['description']?.toString().trim();
    final rawYtId = json['youtubeVideoId']?.toString().trim();
    final rawPublished = json['publishedAt']?.toString().trim();

    return ClipModel(
      id: '${json['id'] ?? ''}'.trim(),
      title: decodeHtmlEntities(json['title'], fallback: 'Clip'),
      description: rawDesc != null && rawDesc.isNotEmpty
          ? decodeHtmlEntities(rawDesc)
          : null,
      sourceType: ClipSourceType.fromApi(json['sourceType']),
      youtubeVideoId: rawYtId != null && rawYtId.isNotEmpty ? rawYtId : null,
      videoUrl: BkoApi.sanitizeMediaUrl(json['videoUrl']),
      thumbnailUrl: BkoApi.sanitizeMediaUrl(json['thumbnailUrl']),
      durationSeconds: _parseIntOrNull(json['durationSeconds']),
      viewsCount: _parseIntOrNull(json['viewsCount']) ?? 0,
      likesCount: _parseIntOrNull(json['likesCount']) ?? 0,
      commentsCount: _parseIntOrNull(json['commentsCount']) ?? 0,
      liked: json['liked'] == true,
      isFeatured: json['isFeatured'] == true,
      publishedAt: rawPublished != null && rawPublished.isNotEmpty
          ? DateTime.tryParse(rawPublished)
          : null,
      podcast: podcastRaw is Map
          ? ClipPodcastRef.fromJson(Map<String, dynamic>.from(podcastRaw))
          : null,
      episode: episodeRaw is Map
          ? ClipEpisodeRef.fromJson(Map<String, dynamic>.from(episodeRaw))
          : null,
    );
  }

  bool get isYoutubeShort => sourceType == ClipSourceType.youtubeShort;
  bool get isUploadedVideo => sourceType == ClipSourceType.uploadedVideo;

  String? get resolvedYoutubeVideoId {
    if (youtubeVideoId != null && youtubeVideoId!.isNotEmpty) {
      return YoutubeUrlParser.tryParseVideoId(youtubeVideoId) ?? youtubeVideoId;
    }
    return YoutubeUrlParser.tryParseVideoId(videoUrl);
  }

  String? get effectiveThumbnailUrl {
    if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) {
      return thumbnailUrl;
    }
    final ytId = resolvedYoutubeVideoId;
    if (ytId != null && ytId.isNotEmpty) {
      return 'https://i.ytimg.com/vi/$ytId/hqdefault.jpg';
    }
    if (episode?.cover != null && episode!.cover!.isNotEmpty) {
      return episode!.cover;
    }
    if (podcast?.cover != null && podcast!.cover!.isNotEmpty) {
      return podcast!.cover;
    }
    return null;
  }

  String? get formattedDuration {
    final sec = durationSeconds;
    if (sec == null || sec <= 0) return null;
    final minutes = sec ~/ 60;
    final remaining = sec % 60;
    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  String get podcastName => podcast?.name ?? '';

  ClipModel copyWith({
    int? viewsCount,
    int? likesCount,
    int? commentsCount,
    bool? liked,
  }) {
    return ClipModel(
      id: id,
      title: title,
      description: description,
      sourceType: sourceType,
      youtubeVideoId: youtubeVideoId,
      videoUrl: videoUrl,
      thumbnailUrl: thumbnailUrl,
      durationSeconds: durationSeconds,
      viewsCount: viewsCount ?? this.viewsCount,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      liked: liked ?? this.liked,
      isFeatured: isFeatured,
      publishedAt: publishedAt,
      podcast: podcast,
      episode: episode,
    );
  }
}

class ClipsPage {
  final List<ClipModel> items;
  final String? nextCursor;
  final int total;
  final int totalAvailable;
  final int unseenTotal;

  const ClipsPage({
    required this.items,
    this.nextCursor,
    this.total = 0,
    int? totalAvailable,
    int? unseenTotal,
  })  : totalAvailable = totalAvailable ?? total,
        unseenTotal = unseenTotal ?? total;

  static const ClipsPage empty = ClipsPage(items: []);

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

class ClipLikeResult {
  final bool liked;
  final int likesCount;

  const ClipLikeResult({
    required this.liked,
    required this.likesCount,
  });
}

int? _parseIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value.toString().trim());
}
