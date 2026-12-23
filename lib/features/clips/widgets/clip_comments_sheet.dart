import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_bounceable.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../../core/widgets/bko_toast.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_modal.dart';
import '../models/clip_comment_model.dart';
import '../models/clip_model.dart';
import '../providers/clips_providers.dart';

/// Bottom Sheet modale de commentaires façon TikTok pour un Clip.
class ClipCommentsSheet extends ConsumerStatefulWidget {
  final ClipModel clip;
  final ValueChanged<int>? onCommentsCountChanged;

  const ClipCommentsSheet({
    super.key,
    required this.clip,
    this.onCommentsCountChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required ClipModel clip,
    ValueChanged<int>? onCommentsCountChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: BkoTheme.mediaScrim.withValues(alpha: 0.55),
      builder: (_) => ClipCommentsSheet(
        clip: clip,
        onCommentsCountChanged: onCommentsCountChanged,
      ),
    );
  }

  @override
  ConsumerState<ClipCommentsSheet> createState() => _ClipCommentsSheetState();
}

class _ClipCommentsSheetState extends ConsumerState<ClipCommentsSheet> {
  static const List<String> _quickEmojis = ['🔥', '❤️', '👏', '😂', '🙌'];

  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  List<ClipCommentModel> _comments = const [];
  String? _nextCursor;
  int _total = 0;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasError = false;
  bool _isSubmitting = false;

  /// Commentaire auquel on répond (si non null, on est en mode réponse).
  ClipCommentModel? _replyingTo;

  /// IDs des commentaires parents dont les réponses sont dépliées.
  final Set<String> _expandedParentIds = <String>{};

  /// IDs des commentaires dont le like est en cours d'envoi.
  final Set<String> _likingIds = <String>{};

  /// IDs des commentaires en cours de suppression.
  final Set<String> _deletingIds = <String>{};

  @override
  void initState() {
    super.initState();
    _total = widget.clip.commentsCount;
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadComments();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _inputController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 160 &&
        !_isLoading &&
        !_isLoadingMore &&
        _nextCursor != null) {
      unawaited(_loadMore());
    }
  }

  void _syncCommentsCount(int nextTotal) {
    final safeTotal = nextTotal < 0 ? 0 : nextTotal;
    _total = safeTotal;
    widget.onCommentsCountChanged?.call(safeTotal);
    try {
      ref
          .read(clipsFeedProvider.notifier)
          .setCommentsCount(widget.clip.id, safeTotal);
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final service = ref.read(clipsServiceProvider);
      final token = ref.read(authProvider).token;
      final page = await service.fetchComments(
        widget.clip.id,
        limit: 20,
        token: token,
      );
      if (!mounted) return;
      setState(() {
        _comments = page.items;
        _nextCursor = page.nextCursor;
        _isLoading = false;
        _hasError = false;
        _syncCommentsCount(page.total);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || _isLoadingMore) return;
    setState(() => _isLoadingMore = true);

    try {
      final service = ref.read(clipsServiceProvider);
      final token = ref.read(authProvider).token;
      final page = await service.fetchComments(
        widget.clip.id,
        limit: 20,
        cursor: cursor,
        token: token,
      );
      if (!mounted) return;
      final existingIds = _comments.map((c) => c.id).toSet();
      final appended =
          page.items.where((c) => existingIds.add(c.id)).toList(growable: false);
      setState(() {
        _comments = [..._comments, ...appended];
        _nextCursor = page.nextCursor;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  void _insertQuickEmoji(String emoji) {
    BkoHaptics.select();
    final text = _inputController.text;
    final selection = _inputController.selection;
    final start = selection.isValid && selection.start >= 0
        ? selection.start
        : text.length;
    final end =
        selection.isValid && selection.end >= 0 ? selection.end : text.length;
    final nextText = text.replaceRange(start, end, emoji);
    _inputController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    _inputFocusNode.requestFocus();
    setState(() {});
  }

  void _startReply(ClipCommentModel target) {
    BkoHaptics.select();
    setState(() {
      _replyingTo = target;
    });
    _inputFocusNode.requestFocus();
  }

  void _cancelReply() {
    BkoHaptics.light();
    setState(() => _replyingTo = null);
  }

  Future<void> _submitComment() async {
    final content = _inputController.text.trim();
    if (content.isEmpty || _isSubmitting) return;

    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      BkoHaptics.warning();
      await AuthRequiredModal.show(
        context,
        actionTitle: 'commenter ce clip',
        onAuthenticated: () async {
          if (mounted) {
            await _submitComment();
          }
        },
      );
      return;
    }

    BkoHaptics.light();
    final targetParent = _replyingTo;
    final effectiveParentId =
        targetParent != null ? (targetParent.parentId ?? targetParent.id) : null;

    setState(() => _isSubmitting = true);

    try {
      final service = ref.read(clipsServiceProvider);
      final result = await service.addComment(
        widget.clip.id,
        content: content,
        parentId: effectiveParentId,
        token: auth.token!,
      );
      if (!mounted) return;

      _inputController.clear();
      setState(() {
        _isSubmitting = false;
        _replyingTo = null;
        if (effectiveParentId == null) {
          _comments = [result.comment, ..._comments];
        } else {
          _expandedParentIds.add(effectiveParentId);
          _comments = _comments.map((parent) {
            if (parent.id != effectiveParentId) return parent;
            final updatedReplies = [...parent.replies, result.comment];
            return parent.copyWith(
              replies: updatedReplies,
              repliesCount: parent.repliesCount + 1,
            );
          }).toList(growable: false);
        }
        _syncCommentsCount(result.commentsCount);
      });
      BkoHaptics.success();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      BkoToast.showError(
        context,
        title: 'Envoi impossible',
        message: 'Impossible de publier votre commentaire pour le moment.',
      );
    }
  }

  Future<void> _toggleCommentLike(ClipCommentModel target) async {
    if (_likingIds.contains(target.id)) return;
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      BkoHaptics.warning();
      await AuthRequiredModal.show(
        context,
        actionTitle: 'aimer ce commentaire',
        onAuthenticated: () async {
          if (mounted) {
            await _toggleCommentLike(target);
          }
        },
      );
      return;
    }

    BkoHaptics.light();
    _likingIds.add(target.id);
    final nextLiked = !target.liked;
    final nextLikesCount =
        (target.likesCount + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);

    _updateCommentInList(
      target.id,
      (c) => c.copyWith(liked: nextLiked, likesCount: nextLikesCount),
    );

    try {
      final service = ref.read(clipsServiceProvider);
      final result = await service.toggleCommentLike(
        widget.clip.id,
        target.id,
        token: auth.token!,
      );
      if (!mounted) return;
      _updateCommentInList(
        target.id,
        (c) => c.copyWith(liked: result.liked, likesCount: result.likesCount),
      );
    } catch (_) {
      if (!mounted) return;
      // Rollback optimiste
      _updateCommentInList(
        target.id,
        (c) => c.copyWith(liked: target.liked, likesCount: target.likesCount),
      );
      BkoToast.showError(
        context,
        title: 'Action impossible',
        message: 'Impossible de mettre à jour votre J’aime.',
      );
    } finally {
      _likingIds.remove(target.id);
    }
  }

  Future<void> _deleteComment(ClipCommentModel target) async {
    if (!target.canDelete || _deletingIds.contains(target.id)) return;
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
      return;
    }

    BkoHaptics.warning();
    _deletingIds.add(target.id);

    try {
      final service = ref.read(clipsServiceProvider);
      final result = await service.deleteComment(
        widget.clip.id,
        target.id,
        token: auth.token!,
      );
      if (!mounted) return;
      if (result.deleted) {
        setState(() {
          if (target.parentId == null) {
            _comments = _comments
                .where((c) => c.id != target.id)
                .toList(growable: false);
          } else {
            _comments = _comments.map((parent) {
              if (parent.id != target.parentId) return parent;
              final nextReplies = parent.replies
                  .where((r) => r.id != target.id)
                  .toList(growable: false);
              return parent.copyWith(
                replies: nextReplies,
                repliesCount:
                    (parent.repliesCount - 1).clamp(0, 1 << 30),
              );
            }).toList(growable: false);
          }
          if (_replyingTo?.id == target.id) {
            _replyingTo = null;
          }
          _syncCommentsCount(result.commentsCount);
        });
      }
    } catch (_) {
      if (!mounted) return;
      BkoToast.showError(
        context,
        title: 'Suppression impossible',
        message: 'Impossible de supprimer ce commentaire.',
      );
    } finally {
      _deletingIds.remove(target.id);
    }
  }

  void _updateCommentInList(
    String commentId,
    ClipCommentModel Function(ClipCommentModel) transform,
  ) {
    setState(() {
      _comments = _comments.map((comment) {
        if (comment.id == commentId) {
          return transform(comment);
        }
        if (comment.replies.any((r) => r.id == commentId)) {
          return comment.copyWith(
            replies: comment.replies
                .map((r) => r.id == commentId ? transform(r) : r)
                .toList(growable: false),
          );
        }
        return comment;
      }).toList(growable: false);
    });
  }

  String _formatRelativeTime(DateTime date) {
    final diff = DateTime.now().difference(date);
    if (diff.inSeconds < 45) return 'à l’instant';
    if (diff.inMinutes < 60) return 'il y a ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'il y a ${diff.inHours} h';
    if (diff.inDays < 7) return 'il y a ${diff.inDays} j';
    if (diff.inDays < 30) return 'il y a ${diff.inDays ~/ 7} sem';
    if (diff.inDays < 365) return 'il y a ${diff.inDays ~/ 30} mois';
    return 'il y a ${diff.inDays ~/ 365} an${diff.inDays >= 730 ? 's' : ''}';
  }

  String _headerTitle() {
    if (_total <= 1) {
      return '$_total commentaire';
    }
    return '$_total commentaires';
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final viewInsetsBottom = mediaQuery.viewInsets.bottom;
    final sheetHeight = (mediaQuery.size.height * 0.68).clamp(340.0, 680.0);

    final bgSurface = BkoTheme.getBgSurface(context);
    final bgElevated = BkoTheme.getBgSurfaceElevated(context);
    final borderSubtle = BkoTheme.getBorderSubtle(context);
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);
    final textMuted = BkoTheme.getTextMuted(context);
    final accent = BkoTheme.getAccent(context);

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: Container(
        key: const Key('clip_comments_sheet'),
        height: sheetHeight,
        decoration: BoxDecoration(
          color: bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: borderSubtle, width: 1),
          ),
        ),
        child: Column(
          children: [
            // Poignée + en-tête
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: borderSubtle,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const SizedBox(width: 36),
                      Expanded(
                        child: Text(
                          _headerTitle(),
                          key: const Key('clip_comments_header_title'),
                          textAlign: TextAlign.center,
                          style: BkoTheme.fontPoppins(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Fermer les commentaires',
                        child: BkoBounceable(
                          key: const Key('clip_comments_close_button'),
                          onTap: () {
                            BkoHaptics.light();
                            Navigator.of(context).pop();
                          },
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: Center(
                              child: Icon(
                                IconsaxPlusLinear.close_circle,
                                size: 22,
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Divider(height: 1, thickness: 1, color: borderSubtle),

            // Liste scrollable des commentaires
            Expanded(
              child: _buildBody(
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                textMuted: textMuted,
                borderSubtle: borderSubtle,
                bgElevated: bgElevated,
                accent: accent,
              ),
            ),

            // Barre fixe en bas : émojis rapides, bandeau réponse, champ texte + bouton envoyer
            Container(
              decoration: BoxDecoration(
                color: bgSurface,
                border: Border(
                  top: BorderSide(color: borderSubtle, width: 1),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Bandeau « Réponse à [Nom] × »
                    if (_replyingTo != null)
                      Container(
                        key: const Key('clip_comments_reply_banner'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        color: bgElevated,
                        child: Row(
                          children: [
                            Icon(
                              IconsaxPlusLinear.undo,
                              size: 14,
                              color: accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Réponse à ${_replyingTo!.author.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BkoTheme.fontPoppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary,
                                ),
                              ),
                            ),
                            GestureDetector(
                              key: const Key('clip_comments_cancel_reply'),
                              onTap: _cancelReply,
                              child: Icon(
                                IconsaxPlusLinear.close_circle,
                                size: 18,
                                color: textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Rangée d'émojis rapides
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: _quickEmojis.map((emoji) {
                          return BkoBounceable(
                            key: Key('clip_quick_emoji_$emoji'),
                            onTap: () => _insertQuickEmoji(emoji),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: bgElevated,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 18),
                              ),
                            ),
                          );
                        }).toList(growable: false),
                      ),
                    ),

                    // Champ de saisie + bouton envoyer
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: bgElevated,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: borderSubtle,
                                  width: 1,
                                ),
                              ),
                              child: TextField(
                                key: const Key('clip_comment_input'),
                                controller: _inputController,
                                focusNode: _inputFocusNode,
                                minLines: 1,
                                maxLines: 3,
                                textInputAction: TextInputAction.send,
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) => _submitComment(),
                                style: BkoTheme.fontPoppins(
                                  fontSize: 13.5,
                                  color: textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Ajouter un commentaire…',
                                  hintStyle: BkoTheme.fontPoppins(
                                    fontSize: 13.5,
                                    color: textMuted,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _buildSendButton(
                            bgElevated: bgElevated,
                            textMuted: textMuted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSendButton({
    required Color bgElevated,
    required Color textMuted,
  }) {
    final hasText = _inputController.text.trim().isNotEmpty;
    return Semantics(
      button: true,
      label: 'Envoyer le commentaire',
      child: BkoBounceable(
        key: const Key('clip_comment_send_button'),
        onTap: hasText && !_isSubmitting ? _submitComment : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: hasText ? BkoTheme.goldAccent : bgElevated,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: BkoTheme.onBrand,
                    ),
                  )
                : Icon(
                    IconsaxPlusBold.send_2,
                    size: 19,
                    color: hasText ? BkoTheme.onBrand : textMuted,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody({
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Color borderSubtle,
    required Color bgElevated,
    required Color accent,
  }) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: BkoTheme.goldAccent,
        ),
      );
    }

    if (_hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                IconsaxPlusLinear.warning_2,
                size: 36,
                color: textMuted,
              ),
              const SizedBox(height: 10),
              Text(
                'Impossible de charger les commentaires',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              BkoBounceable(
                onTap: _loadComments,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: BkoTheme.goldAccent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Réessayer',
                    style: BkoTheme.fontPoppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: BkoTheme.onBrand,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_comments.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: bgElevated,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(
                    IconsaxPlusLinear.message_text,
                    size: 26,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Aucun commentaire pour l’instant',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Lance la discussion sur ce clip !',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 12.5,
                  color: textMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: _comments.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _comments.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: BkoTheme.goldAccent,
                ),
              ),
            ),
          );
        }

        final comment = _comments[index];
        final isExpanded = _expandedParentIds.contains(comment.id);
        final repliesTotal = comment.repliesCount > comment.replies.length
            ? comment.repliesCount
            : comment.replies.length;

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CommentTile(
                comment: comment,
                relativeTime: _formatRelativeTime(comment.createdAt),
                isReply: false,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                textMuted: textMuted,
                bgElevated: bgElevated,
                onLike: () => _toggleCommentLike(comment),
                onReply: () => _startReply(comment),
                onDelete: comment.canDelete
                    ? () => _deleteComment(comment)
                    : null,
              ),
              if (repliesTotal > 0 && comment.replies.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 44),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!isExpanded)
                        GestureDetector(
                          key: Key('clip_expand_replies_${comment.id}'),
                          onTap: () {
                            BkoHaptics.select();
                            setState(() => _expandedParentIds.add(comment.id));
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 22,
                                  height: 1.2,
                                  color: borderSubtle,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Voir $repliesTotal réponse${repliesTotal > 1 ? 's' : ''}',
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  IconsaxPlusLinear.arrow_down_1,
                                  size: 14,
                                  color: textSecondary,
                                ),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        ...comment.replies.map(
                          (reply) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _CommentTile(
                              comment: reply,
                              relativeTime:
                                  _formatRelativeTime(reply.createdAt),
                              isReply: true,
                              textPrimary: textPrimary,
                              textSecondary: textSecondary,
                              textMuted: textMuted,
                              bgElevated: bgElevated,
                              onLike: () => _toggleCommentLike(reply),
                              onReply: () => _startReply(reply),
                              onDelete: reply.canDelete
                                  ? () => _deleteComment(reply)
                                  : null,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            BkoHaptics.select();
                            setState(
                              () => _expandedParentIds.remove(comment.id),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 22,
                                  height: 1.2,
                                  color: borderSubtle,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Masquer les réponses',
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: textMuted,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  IconsaxPlusLinear.arrow_up_2,
                                  size: 14,
                                  color: textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CommentTile extends StatelessWidget {
  final ClipCommentModel comment;
  final String relativeTime;
  final bool isReply;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color bgElevated;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback? onDelete;

  const _CommentTile({
    required this.comment,
    required this.relativeTime,
    required this.isReply,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.bgElevated,
    required this.onLike,
    required this.onReply,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final avatarSize = isReply ? 28.0 : 36.0;
    final initial = comment.author.name.isNotEmpty
        ? comment.author.name.characters.first.toUpperCase()
        : 'A';

    return GestureDetector(
      onLongPress: onDelete,
      behavior: HitTestBehavior.translucent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar
          Container(
            width: avatarSize,
            height: avatarSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bgElevated,
              border: Border.all(
                color: BkoTheme.goldAccent.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: comment.author.avatar != null &&
                    comment.author.avatar!.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: comment.author.avatar!,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Center(
                      child: Text(
                        initial,
                        style: BkoTheme.fontPoppins(
                          fontSize: isReply ? 11 : 13,
                          fontWeight: FontWeight.w700,
                          color: BkoTheme.getAccent(context),
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Text(
                      initial,
                      style: BkoTheme.fontPoppins(
                        fontSize: isReply ? 11 : 13,
                        fontWeight: FontWeight.w700,
                        color: BkoTheme.getAccent(context),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 10),

          // Nom, date, contenu, actions
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        comment.author.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '· $relativeTime',
                      style: BkoTheme.fontPoppins(
                        fontSize: 11,
                        color: textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  comment.content,
                  style: BkoTheme.fontPoppins(
                    fontSize: 13.5,
                    height: 1.35,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    GestureDetector(
                      key: Key('clip_comment_reply_${comment.id}'),
                      onTap: onReply,
                      child: Text(
                        'Répondre',
                        style: BkoTheme.fontPoppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: textMuted,
                        ),
                      ),
                    ),
                    if (onDelete != null) ...[
                      const SizedBox(width: 16),
                      GestureDetector(
                        key: Key('clip_comment_delete_${comment.id}'),
                        onTap: onDelete,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              IconsaxPlusLinear.trash,
                              size: 13,
                              color: BkoTheme.getError(context),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Supprimer',
                              style: BkoTheme.fontPoppins(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: BkoTheme.getError(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(width: 10),

          // Bouton J'aime + compteur
          BkoBounceable(
            key: Key('clip_comment_like_${comment.id}'),
            onTap: onLike,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    comment.liked
                        ? IconsaxPlusBold.heart
                        : IconsaxPlusLinear.heart,
                    size: 18,
                    color: comment.liked
                        ? BkoTheme.getError(context)
                        : textMuted,
                  ),
                  if (comment.likesCount > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${comment.likesCount}',
                      style: BkoTheme.fontPoppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
