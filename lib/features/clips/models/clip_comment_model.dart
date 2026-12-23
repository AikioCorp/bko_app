import '../../../core/network/bko_api.dart';
import '../../../core/utils/html_entity_decoder.dart';

class ClipCommentAuthor {
  final String id;
  final String name;
  final String? avatar;

  const ClipCommentAuthor({
    required this.id,
    required this.name,
    this.avatar,
  });

  factory ClipCommentAuthor.fromJson(Map<String, dynamic> json) {
    return ClipCommentAuthor(
      id: '${json['id'] ?? ''}'.trim(),
      name: decodeHtmlEntities(json['name'], fallback: 'Auditeur'),
      avatar: BkoApi.sanitizeMediaUrl(json['avatar']),
    );
  }
}

class ClipCommentModel {
  final String id;
  final String clipId;
  final String? parentId;
  final String content;
  final int likesCount;
  final bool liked;
  final int repliesCount;
  final List<ClipCommentModel> replies;
  final bool canDelete;
  final DateTime createdAt;
  final ClipCommentAuthor author;

  const ClipCommentModel({
    required this.id,
    required this.clipId,
    this.parentId,
    required this.content,
    this.likesCount = 0,
    this.liked = false,
    this.repliesCount = 0,
    this.replies = const [],
    this.canDelete = false,
    required this.createdAt,
    required this.author,
  });

  factory ClipCommentModel.fromJson(Map<String, dynamic> json) {
    final rawParentId = json['parentId']?.toString().trim();
    final rawReplies = json['replies'];
    final parsedReplies = rawReplies is List
        ? rawReplies
            .whereType<Map>()
            .map((e) => ClipCommentModel.fromJson(Map<String, dynamic>.from(e)))
            .where((r) => r.id.isNotEmpty)
            .toList(growable: false)
        : const <ClipCommentModel>[];

    final rawAuthor = json['author'];
    final author = rawAuthor is Map
        ? ClipCommentAuthor.fromJson(Map<String, dynamic>.from(rawAuthor))
        : const ClipCommentAuthor(id: '', name: 'Auditeur');

    final rawCreatedAt = json['createdAt']?.toString().trim();
    final createdAt = (rawCreatedAt != null && rawCreatedAt.isNotEmpty)
        ? (DateTime.tryParse(rawCreatedAt) ?? DateTime.now())
        : DateTime.now();

    final parsedRepliesCount =
        _parseIntOrNull(json['repliesCount']) ?? parsedReplies.length;

    return ClipCommentModel(
      id: '${json['id'] ?? ''}'.trim(),
      clipId: '${json['clipId'] ?? ''}'.trim(),
      parentId:
          rawParentId != null && rawParentId.isNotEmpty ? rawParentId : null,
      content: decodeHtmlEntities(json['content'], fallback: '').trim(),
      likesCount: _parseIntOrNull(json['likesCount']) ?? 0,
      liked: json['liked'] == true,
      repliesCount: parsedRepliesCount,
      replies: parsedReplies,
      canDelete: json['canDelete'] == true,
      createdAt: createdAt,
      author: author,
    );
  }

  ClipCommentModel copyWith({
    int? likesCount,
    bool? liked,
    int? repliesCount,
    List<ClipCommentModel>? replies,
  }) {
    return ClipCommentModel(
      id: id,
      clipId: clipId,
      parentId: parentId,
      content: content,
      likesCount: likesCount ?? this.likesCount,
      liked: liked ?? this.liked,
      repliesCount: repliesCount ?? this.repliesCount,
      replies: replies ?? this.replies,
      canDelete: canDelete,
      createdAt: createdAt,
      author: author,
    );
  }
}

class ClipCommentsPage {
  final List<ClipCommentModel> items;
  final String? nextCursor;
  final int total;

  const ClipCommentsPage({
    required this.items,
    this.nextCursor,
    this.total = 0,
  });

  static const ClipCommentsPage empty = ClipCommentsPage(items: []);

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

class AddClipCommentResult {
  final ClipCommentModel comment;
  final int commentsCount;

  const AddClipCommentResult({
    required this.comment,
    required this.commentsCount,
  });
}

class DeleteClipCommentResult {
  final bool deleted;
  final int commentsCount;

  const DeleteClipCommentResult({
    required this.deleted,
    required this.commentsCount,
  });
}

int? _parseIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value.toString().trim());
}
