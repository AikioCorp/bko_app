import '../../core/utils/episode_publication_formatter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/widgets/app_header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/network/bko_api.dart';
import '../../core/routing/deep_link_config.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/utils/html_entity_decoder.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_download_toast.dart';
import '../../core/widgets/bko_toast.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/creator_support_coming_soon.dart';
import '../../core/widgets/netflix_detail_sheet.dart';
import '../../core/widgets/skeleton_loaders.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_modal.dart';
import '../downloads/download_manager.dart';
import '../library/library_screen.dart';
import '../library/widgets/playlist_picker_sheet.dart';
import '../player/widgets/bko_play_button.dart';
import '../player/youtube_player_widget.dart';
import '../shell/shell_providers.dart';
import 'widgets/episode_actions_sheet.dart';
import 'widgets/episode_comments_sheet.dart';

class EpisodeDetailsScreen extends ConsumerStatefulWidget {
  final String podcastSlug;
  final String episodeSlug;

  const EpisodeDetailsScreen({
    super.key,
    required this.podcastSlug,
    required this.episodeSlug,
  });

  @override
  ConsumerState<EpisodeDetailsScreen> createState() =>
      _EpisodeDetailsScreenState();
}

class _EpisodeDetailsScreenState extends ConsumerState<EpisodeDetailsScreen> {
  Map<String, dynamic>? _episode;
  Map<String, dynamic>? _podcast;
  bool _isLoading = true;

  bool _isLiked = false;
  int _likesCount = 0;
  bool _isSaved = false;
  int _commentsCount = 0;
  bool _isTogglingLike = false;
  bool _isTogglingSave = false;
  bool _descriptionExpanded = false;

  List<Map<String, String>> _chapters = [];
  late final StateController<String?> _inlineVideoController;
  String? _claimedInlineVideoEpisodeId;

  @override
  void initState() {
    super.initState();
    _inlineVideoController = ref.read(inlineVideoEpisodeIdProvider.notifier);
    _fetchEpisodeDetails();
  }

  @override
  void dispose() {
    final claimed = _claimedInlineVideoEpisodeId;
    _claimedInlineVideoEpisodeId = null;
    if (claimed != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_inlineVideoController.mounted &&
            _inlineVideoController.state == claimed) {
          _inlineVideoController.state = null;
        }
      });
    }
    super.dispose();
  }

  void _claimInlineVideoNow(String episodeId) {
    if (episodeId.isEmpty) return;
    _claimedInlineVideoEpisodeId = episodeId;
    if (_inlineVideoController.mounted &&
        _inlineVideoController.state != episodeId) {
      _inlineVideoController.state = episodeId;
    }
  }

  void _syncInlineVideoPostFrame(String? desiredEpisodeId) {
    if (_claimedInlineVideoEpisodeId == desiredEpisodeId) {
      if (desiredEpisodeId == null) return;
      if (_inlineVideoController.mounted &&
          _inlineVideoController.state == desiredEpisodeId) {
        return;
      }
    }
    final previous = _claimedInlineVideoEpisodeId;
    _claimedInlineVideoEpisodeId = desiredEpisodeId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_inlineVideoController.mounted) return;
      if (desiredEpisodeId != null && desiredEpisodeId.isNotEmpty) {
        if (_inlineVideoController.state != desiredEpisodeId) {
          _inlineVideoController.state = desiredEpisodeId;
        }
      } else if (previous != null && _inlineVideoController.state == previous) {
        _inlineVideoController.state = null;
      }
    });
  }

  Future<void> _fetchEpisodeDetails() => _loadEpisodeFromApi();

  Future<void> _loadEpisodeFromApi() async {
    try {
      final token = ref.read(authProvider).token;
      dynamic data;
      if (widget.podcastSlug.trim().isNotEmpty) {
        data = await BkoApi.get(
          '/podcasts/${Uri.encodeComponent(widget.podcastSlug)}/episodes/${Uri.encodeComponent(widget.episodeSlug)}',
          token: token,
        );
      } else {
        data = await _resolveEpisodeBySlugOrId(widget.episodeSlug, token: token);
      }
      if (data is! Map) throw const ApiException('Épisode introuvable.');
      final episode = Map<String, dynamic>.from(data);
      final podcast = episode['podcast'] is Map
          ? Map<String, dynamic>.from(episode['podcast'] as Map)
          : null;

      final viewer = episode['viewer'] is Map ? episode['viewer'] as Map : null;
      final countObj =
          episode['_count'] is Map ? episode['_count'] as Map : null;

      final isLiked = viewer?['isLiked'] == true;
      final isSaved = viewer?['isSaved'] == true;
      final likesCount = (countObj?['EpisodeLike'] as num?)?.toInt() ?? 0;
      final commentsCount = (countObj?['Comment'] as num?)?.toInt() ?? 0;

      List<Map<String, String>> chapters = [];
      final episodeId = episode['id'];
      if (episodeId is String && episodeId.isNotEmpty) {
        try {
          final chapterData = await BkoApi.get('/episodes/$episodeId/chapters');
          if (chapterData is List) {
            chapters = chapterData.whereType<Map>().map((chapter) {
              final value = Map<String, dynamic>.from(chapter);
              return {
                'time': _formatChapterTime(value['startTimeMs']),
                'title': '${value['title'] ?? ''}',
              };
            }).toList();
          }
        } catch (_) {}
      }

      if (!mounted) return;
      final loadedEpisodeId = '${episode['id'] ?? ''}';
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      final activeNow = ref.read(activeEpisodeProvider);
      if (isCurrentRoute &&
          loadedEpisodeId.isNotEmpty &&
          activeNow.hasActiveEpisode &&
          activeNow.mode == 'VIDEO' &&
          activeNow.episodeId == loadedEpisodeId &&
          !ref.read(isFullPlayerOpenProvider)) {
        _claimInlineVideoNow(loadedEpisodeId);
      }
      setState(() {
        _podcast = podcast;
        _episode = episode;
        _chapters = chapters;
        _isLiked = isLiked;
        _isSaved = isSaved;
        _likesCount = likesCount;
        _commentsCount = commentsCount;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatChapterTime(dynamic milliseconds) {
    final seconds = ((milliseconds as num?)?.toInt() ?? 0) ~/ 1000;
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _startPlayback(String mode) async {
    final episode = _episode;
    if (episode == null) return;
    final audioUrl = BkoApi.extractAudioUrl(episode);
    final videoUrl = BkoApi.extractVideoUrl(episode);
    final durationSeconds = episode['durationSeconds'] as num? ?? 0;
    final episodeId = '${episode['id'] ?? ''}';

    final downloads = ref.read(downloadProvider);
    final downloadTask = downloads.cast<DownloadTask?>().firstWhere(
          (t) => t?.episodeId == episodeId,
          orElse: () => null,
        );
    final localAudio = downloadTask?.status == DownloadStatus.completed
        ? downloadTask?.localPath
        : null;

    if (mode == 'VIDEO' && episodeId.isNotEmpty) {
      _claimInlineVideoNow(episodeId);
    }

    await ref.read(activeEpisodeProvider.notifier).handlePlayOrPause(
          title: '${episode['title'] ?? ''}',
          showName: '${_podcast?['name'] ?? ''}',
          duration: durationSeconds > 0
              ? '${(durationSeconds / 60).round()} min'
              : '',
          coverUrl: BkoApi.extractCoverUrl(episode, podcast: _podcast) ?? '${episode['cover'] ?? _podcast?['cover'] ?? ''}',
          audioUrl: localAudio ?? audioUrl,
          videoUrl: videoUrl,
          hasAudio: audioUrl != null || localAudio != null,
          hasVideo: videoUrl != null,
          initialMode: mode,
          episodeId: episodeId,
          podcastId: '${_podcast?['id'] ?? ''}',
          podcastSlug: '${_podcast?['slug'] ?? widget.podcastSlug}',
          episodeSlug: '${episode['slug'] ?? widget.episodeSlug}',
        );
  }

  void _seekToTimestamp(String time) {
    final parts = time.split(':');
    if (parts.length == 2) {
      final minutes = int.tryParse(parts[0]) ?? 0;
      final seconds = int.tryParse(parts[1]) ?? 0;
      final pos = Duration(minutes: minutes, seconds: seconds);

      ref.read(activeEpisodeProvider.notifier).seek(pos);

      BkoToast.showInfo(
        context,
        title: 'Chapitre',
        message: 'Position $time',
        icon: IconsaxPlusBold.clock_1,
        accentColor: BkoTheme.goldAccent,
        duration: const Duration(seconds: 2),
      );
    }
  }

  Future<dynamic> _resolveEpisodeBySlugOrId(
    String episodeSlugOrId, {
    String? token,
  }) async {
    final cleanKey = episodeSlugOrId.trim();
    if (cleanKey.isEmpty) {
      throw const ApiException('Épisode introuvable.');
    }

    try {
      final direct = await BkoApi.get(
        '/episodes/${Uri.encodeComponent(cleanKey)}',
        token: token,
      );
      if (direct is Map) return direct;
    } catch (_) {
      // Fallback via le catalogue d'épisodes si l'API n'expose pas /episodes/:slug directement.
    }

    final catalog = await BkoApi.get(
      '/episodes/catalog?q=${Uri.encodeComponent(cleanKey)}&limit=10',
      token: token,
    );
    final items = catalog is Map && catalog['items'] is List
        ? (catalog['items'] as List)
        : (catalog is List ? catalog : const <dynamic>[]);

    for (final raw in items) {
      if (raw is! Map) continue;
      final epSlug = '${raw['slug'] ?? ''}'.trim();
      final epId = '${raw['id'] ?? ''}'.trim();
      if (epSlug == cleanKey || epId == cleanKey) {
        final podcast = raw['podcast'] is Map ? raw['podcast'] as Map : null;
        final pSlug = '${podcast?['slug'] ?? ''}'.trim();
        if (pSlug.isNotEmpty && epSlug.isNotEmpty) {
          return BkoApi.get(
            '/podcasts/${Uri.encodeComponent(pSlug)}/episodes/${Uri.encodeComponent(epSlug)}',
            token: token,
          );
        }
        return raw;
      }
    }

    throw const ApiException('Épisode introuvable.');
  }

  Future<void> _shareEpisode() async {
    final episodeSlug = '${_episode?['slug'] ?? widget.episodeSlug}';
    final podcastSlug = '${_podcast?['slug'] ?? widget.podcastSlug}';
    // ignore: deprecated_member_use
    await Share.share(
      BkoDeepLinks.episodeShareUrl(
        podcastSlug: podcastSlug,
        episodeSlug: episodeSlug,
      ),
    );
  }

  Future<void> _toggleLike() async {
    final episodeId = _episode?['id'];
    final auth = ref.read(authProvider);
    if (episodeId is! String || episodeId.isEmpty) return;
    if (!auth.isAuthenticated || auth.token == null) {
      AuthRequiredModal.show(context, actionTitle: 'aimer cet épisode',
          onAuthenticated: () {
        if (mounted) return _toggleLike();
      });
      return;
    }
    if (_isTogglingLike) return;
    setState(() => _isTogglingLike = true);

    final wasLiked = _isLiked;
    final prevCount = _likesCount;

    // Optimistic update
    setState(() {
      _isLiked = !wasLiked;
      _likesCount =
          wasLiked ? (_likesCount - 1).clamp(0, 999999) : _likesCount + 1;
    });

    try {
      if (wasLiked) {
        await BkoApi.delete('/episodes/$episodeId/likes', token: auth.token);
      } else {
        await BkoApi.post('/episodes/$episodeId/likes', {}, token: auth.token);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLiked = wasLiked;
          _likesCount = prevCount;
        });
        BkoToast.showError(
          context,
          title: 'Action impossible',
          message: 'Impossible d’enregistrer votre réaction.',
        );
      }
    } finally {
      if (mounted) setState(() => _isTogglingLike = false);
    }
  }

  Future<void> _toggleSave() async {
    final episodeId = _episode?['id'];
    final auth = ref.read(authProvider);
    if (episodeId is! String || episodeId.isEmpty) return;
    if (!auth.isAuthenticated || auth.token == null) {
      AuthRequiredModal.show(context, actionTitle: 'enregistrer cet épisode',
          onAuthenticated: () {
        if (mounted) return _toggleSave();
      });
      return;
    }
    if (_isTogglingSave) return;
    setState(() => _isTogglingSave = true);

    final wasSaved = _isSaved;
    setState(() => _isSaved = !wasSaved);

    try {
      if (wasSaved) {
        await BkoApi.delete('/episodes/$episodeId/save', token: auth.token);
      } else {
        await BkoApi.post('/episodes/$episodeId/save', {}, token: auth.token);
      }
      if (mounted) {
        ref.read(libraryUpdateSignalProvider.notifier).state++;
        BkoToast.showLibrary(
          context,
          title: _episode?['title'] ?? 'Épisode',
          podcastName: _episode?['podcast']?['name'],
          isSaved: !wasSaved,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSaved = wasSaved);
        BkoToast.showError(
          context,
          title: 'Action impossible',
          message: 'Impossible de modifier l’enregistrement.',
        );
      }
    } finally {
      if (mounted) setState(() => _isTogglingSave = false);
    }
  }

  void _openComments() {
    final episodeId = _episode?['id'];
    final title = _episode?['title'] ?? 'Épisode';
    if (episodeId == null) return;
    EpisodeCommentsSheet.show(
      context,
      episodeId: '$episodeId',
      episodeTitle: title,
      onCommentCountChanged: (newCount) {
        if (mounted) setState(() => _commentsCount = newCount);
      },
    );
  }

  void _openMoreActions() {
    if (_episode == null) return;
    EpisodeActionsSheet.show(
      context,
      _episode!,
      onSavedStateChanged: () {
        _loadEpisodeFromApi();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final bgSurf = BkoTheme.getBgSurface(context);
    final borderSub = BkoTheme.getBorderSubtle(context);

    if (_isLoading) {
      return Scaffold(
        backgroundColor: BkoTheme.getBgObsidian(context),
        appBar: AppBar(
          actions: [
            const AppHeaderActions(),
            NetflixSheetCloseButton(
              fallbackLocation: '/podcasts/${widget.podcastSlug}',
            ),
            const SizedBox(width: 4),
          ],
          elevation: 0,
          backgroundColor: Colors.transparent,
          leading: AppBackButton(
            color: BkoTheme.onMedia,
            fallbackLocation: '/podcasts/${widget.podcastSlug}',
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: BkoSkeletonBox(
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
              ),
              const SizedBox(height: 20),
              BkoSkeletonBox(
                width: double.infinity,
                height: 24,
                borderRadius: BorderRadius.circular(6),
              ),
              const SizedBox(height: 10),
              BkoSkeletonBox(
                width: 160,
                height: 14,
                borderRadius: BorderRadius.circular(6),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: BkoSkeletonBox(
                      height: 50,
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                  const SizedBox(width: 14),
                  const BkoSkeletonBox(
                    width: 48,
                    height: 48,
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              BkoSkeletonBox(
                width: double.infinity,
                height: 80,
                borderRadius: BorderRadius.circular(12),
              ),
            ],
          ),
        ),
      );
    }

    final title =
        decodeHtmlEntities(_episode?['title'], fallback: 'Détail Épisode');
    final description = decodeHtmlEntities(
      _episode?['description'],
      fallback: 'Aucune description disponible pour cet épisode.',
    );
    final cover = BkoApi.extractCoverUrl(_episode ?? const {}, podcast: _podcast) ?? (_episode?['cover'] ?? _podcast?['cover'] ?? '');
    final podcastName =
        decodeHtmlEntities(_podcast?['name'], fallback: 'Podcast');
    final durationSec = _episode?['durationSeconds'] ?? 2400;
    final minutes = (durationSec / 60).round();
    final durationLabel = '$minutes min';
    final publication = formatEpisodePublication(_episode ?? const {});
    final episodeId = '${_episode?['id'] ?? ''}';

    final downloads = ref.watch(downloadProvider);
    final downloadTask = downloads.cast<DownloadTask?>().firstWhere(
          (t) => t?.episodeId == episodeId,
          orElse: () => null,
        );
    final isDownloaded = downloadTask?.status == DownloadStatus.completed;
    final isDownloading = downloadTask?.status == DownloadStatus.downloading;

    final sources = (_episode?['mediaSources'] as List<dynamic>?) ?? [];
    String? videoUrl = _episode?['primaryVideoSource']?['embedUrl'] ??
        _episode?['primaryVideoSource']?['externalUrl'];
    if (videoUrl == null) {
      for (var s in sources) {
        if (s['type'] == 'VIDEO') {
          videoUrl = s['embedUrl'] ?? s['externalUrl'];
          break;
        }
      }
    }
    final bool hasVideo = videoUrl != null && videoUrl.isNotEmpty;
    final bool hasAudio = BkoApi.extractAudioUrl(_episode ?? const {}) != null;

    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: AppBackButton(
          color: BkoTheme.getTextPrimary(context),
          fallbackLocation: '/podcasts/${widget.podcastSlug}',
        ),
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              _isLiked ? IconsaxPlusBold.heart : IconsaxPlusLinear.heart,
              color: _isLiked ? BkoTheme.getError(context) : BkoTheme.getTextPrimary(context),
              size: 21,
            ),
            tooltip: _isLiked ? 'Ne plus aimer' : 'Aimer cet épisode',
            onPressed: () {
              BkoHaptics.light();
              _toggleLike();
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _isSaved ? 'Retirer des favoris' : 'Enregistrer',
            icon: Icon(
              _isSaved ? IconsaxPlusBold.archive_add : IconsaxPlusLinear.archive_add,
              color: _isSaved ? BkoTheme.goldAccent : BkoTheme.getTextPrimary(context),
              size: 21,
            ),
            onPressed: () {
              BkoHaptics.light();
              _toggleSave();
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Partager',
            icon: Icon(IconsaxPlusLinear.share, color: BkoTheme.getTextPrimary(context), size: 21),
            onPressed: () {
              BkoHaptics.select();
              _shareEpisode();
            },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Plus d\'options',
            icon: Icon(IconsaxPlusLinear.more, color: BkoTheme.getTextPrimary(context), size: 21),
            onPressed: () {
              BkoHaptics.select();
              _openMoreActions();
            },
          ),
          NetflixSheetCloseButton(
            fallbackLocation: '/podcasts/${widget.podcastSlug}',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) =>
            handleShellScrollNotification(notification, ref),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Media Header Player/Cover
            () {
              final active = ref.watch(activeEpisodeProvider);
              final isFullPlayerOpen = ref.watch(isFullPlayerOpenProvider);
              final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
              final bool isThisEpisodeActive =
                  active.hasActiveEpisode && active.episodeId == episodeId;
              final bool isVideoPlayingHere = isCurrentRoute &&
                  isThisEpisodeActive &&
                  active.mode == 'VIDEO' &&
                  !isFullPlayerOpen;

              _syncInlineVideoPostFrame(
                  isVideoPlayingHere ? episodeId : null);

              if (isVideoPlayingHere) {
                return BkoYoutubePlayerWidget(
                  key: ValueKey('inline-video-$episodeId'),
                  coverUrl: cover,
                  videoUrl: videoUrl,
                  isPlaying: active.isPlaying || active.isBuffering,
                  startPosition: active.currentPosition,
                  videoSeekRequestId: active.videoSeekRequestId,
                  videoSeekTarget: active.videoSeekTarget,
                  playbackSpeed: active.playbackSpeed,
                  onProgressChanged: (cur, tot) {
                    ref
                        .read(activeEpisodeProvider.notifier)
                        .onVideoProgress(cur, tot);
                  },
                  onPlayingChanged: (playing) {
                    ref
                        .read(activeEpisodeProvider.notifier)
                        .onVideoStateChanged(isPlaying: playing);
                  },
                  onEnded: () {
                    ref.read(activeEpisodeProvider.notifier).onVideoEnded();
                  },
                  onPlaybackError: (msg) {
                    ref.read(activeEpisodeProvider.notifier).onVideoError(msg);
                  },
                );
              }

              return Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: cover.isNotEmpty && cover.startsWith('http')
                          ? CachedNetworkImage(
                              imageUrl: cover,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                color: BkoTheme.getBgSurface(context),
                                child: const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: BkoTheme.goldAccent,
                                  ),
                                ),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                color: BkoTheme.getBgSurface(context),
                                child: Icon(Icons.graphic_eq_rounded,
                                    color: BkoTheme.getAccent(context), size: 64),
                              ),
                            )
                          : Container(
                              color: BkoTheme.getBgSurface(context),
                              child: Icon(Icons.graphic_eq_rounded,
                                  color: BkoTheme.getAccent(context), size: 64),
                            ),
                    ),
                  ),
                  if (hasVideo)
                    Positioned(
                      bottom: 12,
                      right: 12,
                      child: BkoBounceable(
                        onTap: () => _startPlayback('VIDEO'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: BkoTheme.mediaScrim,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: BkoTheme.goldAccent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(IconsaxPlusBold.video,
                                  color: BkoTheme.goldAccent, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                'REGARDER EN VIDÉO',
                                style: BkoTheme.fontLato(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: BkoTheme.onMedia,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }(),

            const SizedBox(height: 18),

            // 2. Podcast Title & Link
            GestureDetector(
              onTap: () {
                final slug = _podcast?['slug'] ?? widget.podcastSlug;
                context.push('/podcasts/$slug');
              },
              child: Row(
                children: [
                  Icon(Icons.podcasts_rounded,
                      color: BkoTheme.getAccent(context), size: 18),
                  const SizedBox(width: 8),
                  Text(
                    podcastName,
                    style: BkoTheme.fontLato(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: BkoTheme.getAccent(context),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: BkoTheme.getAccent(context), size: 18),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // 3. Episode Title
            Text(
              title,
              style: BkoTheme.fontLato(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: textPri,
                height: 1.3,
              ),
            ),

            const SizedBox(height: 8),

            // Métadonnées compactes, avec retour à la ligne si nécessaire.
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(durationLabel,
                    style: BkoTheme.fontLato(fontSize: 12, color: textSec)),
                if (publication.isNotEmpty)
                  Text(publication,
                      semanticsLabel: 'Publié : $publication',
                      style: BkoTheme.fontLato(fontSize: 12, color: textSec)),
                if (isDownloaded)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(IconsaxPlusLinear.document_download,
                          size: 14, color: BkoTheme.getAccent(context)),
                      const SizedBox(width: 4),
                      Text('Hors ligne',
                          style: BkoTheme.fontLato(
                              fontSize: 12,
                              color: BkoTheme.getAccent(context))),
                    ],
                  ),
              ],
            ),

            const SizedBox(height: 18),

            // 5. Main Play Buttons (ÉCOUTER / REGARDER)
            Row(
              children: [
                if (hasAudio)
                  Expanded(
                    child: BkoPlayButton.pill(
                      episodeId: episodeId,
                      title: title,
                      showName: podcastName,
                      duration: durationLabel,
                      coverUrl: cover,
                      audioUrl: downloadTask?.localPath ?? BkoApi.extractAudioUrl(_episode ?? const {}),
                      videoUrl: videoUrl,
                      hasAudio: hasAudio,
                      hasVideo: hasVideo,
                      initialMode: 'AUDIO',
                      podcastId: '${_podcast?['id'] ?? ''}',
                      podcastSlug: _podcast?['slug'] ?? widget.podcastSlug,
                      episodeSlug: _episode?['slug'] ?? widget.episodeSlug,
                    ),
                  ),
                if (hasAudio && hasVideo) const SizedBox(width: 12),
                if (hasVideo)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final active = ref.watch(activeEpisodeProvider);
                        final isThisVideoPlaying = active.hasActiveEpisode &&
                            active.episodeId == episodeId &&
                            active.mode == 'VIDEO' &&
                            active.isPlaying;
                        return OutlinedButton.icon(
                          onPressed: () => _startPlayback('VIDEO'),
                          icon: Icon(
                            isThisVideoPlaying
                                ? IconsaxPlusBold.pause
                                : IconsaxPlusBold.play,
                            color: BkoTheme.getAccent(context),
                            size: 18,
                          ),
                          label: Text(
                            isThisVideoPlaying ? 'PAUSE' : 'REGARDER',
                            style: BkoTheme.fontLato(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: textPri,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: BkoTheme.goldAccent),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 14),

            // 6. Secondary Action Row (Télécharger, Enregistrer, Playlist, Plus)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderSub),
              ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    // Télécharger (uniquement si une source audio téléchargeable existe)
                    if (hasAudio)
                      Expanded(
                        child: _buildActionButton(
                          icon: isDownloaded
                              ? Icons.download_done_rounded
                              : isDownloading
                                  ? Icons.downloading_rounded
                                  : Icons.download_rounded,
                          iconColor: isDownloaded
                              ? BkoTheme.getAccent(context)
                              : isDownloading
                                  ? BkoTheme.getAccent(context)
                                  : textPri,
                          label: isDownloaded
                              ? 'Téléchargé'
                              : isDownloading
                                  ? '${((downloadTask?.progress ?? 0) * 100).toInt()}%'
                                  : 'Télécharger',
                          onTap: () async {
                            if (_episode == null) return;
                            if (isDownloaded) {
                              ref
                                  .read(downloadProvider.notifier)
                                  .deleteTask(episodeId);
                              BkoToast.showInfo(
                                context,
                                title: 'Téléchargement retiré',
                                message: _episode?['title'],
                                icon: IconsaxPlusBold.document_download,
                              );
                            } else {
                              try {
                                await ref
                                    .read(downloadProvider.notifier)
                                    .startDownload(_episode!);
                                if (!context.mounted) return;
                                BkoDownloadToast.show(
                                  context,
                                  title: _episode?['title'] ?? 'Épisode',
                                  podcastName: _episode?['podcast']?['name'],
                                );
                              } on DownloadLimitException {
                                if (!context.mounted) return;
                                DownloadLimitDialog.show(context,
                                    onAuthenticated: () async {
                                  if (mounted) {
                                    await ref
                                        .read(downloadProvider.notifier)
                                        .startDownload(_episode!);
                                  }
                                });
                              }
                            }
                          },
                        ),
                      ),

                    // Enregistrer / Favoris
                    Expanded(
                      child: _buildActionButton(
                        icon: _isSaved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        iconColor: _isSaved ? BkoTheme.getAccent(context) : textPri,
                        label: _isSaved ? 'Enregistré' : 'Enregistrer',
                        onTap: _toggleSave,
                      ),
                    ),

                    // Ajouter à une playlist
                    Expanded(
                      child: _buildActionButton(
                        icon: Icons.playlist_add_rounded,
                        iconColor: textPri,
                        label: 'Playlist',
                        onTap: () {
                          if (_episode != null) {
                            PlaylistPickerSheet.show(context, _episode!);
                          }
                        },
                      ),
                    ),

                    // Plus (...)
                    Expanded(
                      child: _buildActionButton(
                        icon: Icons.more_horiz_rounded,
                        iconColor: textPri,
                        label: 'Plus',
                        onTap: _openMoreActions,
                      ),
                    ),
                  ],
                ),
            ),

            const SizedBox(height: 18),

            // 7. Community Row: Aimer (Likes Count), Commenter (Comments Count), Partager
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderSub),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Aimer with count
                  GestureDetector(
                    onTap: _toggleLike,
                    child: Row(
                      children: [
                        Icon(
                          _isLiked
                              ? IconsaxPlusBold.heart
                              : IconsaxPlusLinear.heart,
                          color: _isLiked ? BkoTheme.getError(context) : BkoTheme.getTextSecondary(context),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$_likesCount',
                          style: BkoTheme.fontLato(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: _isLiked ? BkoTheme.getError(context) : textPri,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Commenter with count
                  GestureDetector(
                    onTap: _openComments,
                    child: Row(
                      children: [
                        Icon(
                          IconsaxPlusLinear.messages_2,
                          color: BkoTheme.getTextSecondary(context),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$_commentsCount',
                          style: BkoTheme.fontLato(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: textPri,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'avis',
                          style: BkoTheme.fontLato(
                            fontSize: 12,
                            color: textSec,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Partager
                  GestureDetector(
                    onTap: _shareEpisode,
                    child: Row(
                      children: [
                        Icon(
                          Icons.share_rounded,
                          color: BkoTheme.getTextSecondary(context),
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Partager',
                          style: BkoTheme.fontLato(
                            fontSize: 13,
                            color: textSec,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            CreatorSupportBanner(showName: podcastName),

            const SizedBox(height: 24),

            // 8. Description Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'À propos de cet épisode',
                  style: BkoTheme.fontLato(
                      fontSize: 15, fontWeight: FontWeight.w900, color: textPri),
                ),
                if (description.length > 140)
                  BkoBounceable(
                    onTap: () {
                      BkoHaptics.light();
                      setState(() => _descriptionExpanded = !_descriptionExpanded);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _descriptionExpanded ? 'Réduire' : 'Déplier',
                          style: BkoTheme.fontLato(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: BkoTheme.getAccent(context),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          _descriptionExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: BkoTheme.getAccent(context),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            AnimatedCrossFade(
              firstChild: Text(
                description,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: BkoTheme.fontLato(
                    fontSize: 13.5, color: textSec, height: 1.5),
              ),
              secondChild: Text(
                description,
                style: BkoTheme.fontLato(
                    fontSize: 13.5, color: textSec, height: 1.5),
              ),
              crossFadeState: _descriptionExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 200),
            ),
            if (description.length > 140) ...[
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () {
                  BkoHaptics.light();
                  setState(() => _descriptionExpanded = !_descriptionExpanded);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    _descriptionExpanded ? 'Afficher moins' : 'Afficher plus...',
                    style: BkoTheme.fontLato(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: BkoTheme.getAccent(context),
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 24),

            // 9. Discussion / Commentaires Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Commentaires & discussion',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontLato(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: textPri),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openComments,
                  icon: Icon(Icons.edit_note_rounded,
                      color: BkoTheme.getAccent(context), size: 18),
                  label: Text(
                    'Écrire',
                    style: BkoTheme.fontLato(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: BkoTheme.getAccent(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _openComments,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: bgSurf,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderSub),
                ),
                child: Row(
                  children: [
                    Icon(Icons.chat_bubble_outline_rounded,
                        color: BkoTheme.getAccent(context), size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _commentsCount > 0
                            ? 'Voir les $_commentsCount commentaires ou donner votre avis...'
                            : 'Aucun commentaire. Soyez le premier à commenter !',
                        style: BkoTheme.fontLato(
                          fontSize: 13,
                          color: textSec,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        color: BkoTheme.getTextSecondary(context), size: 20),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 28),

            // 10. Chapitres Section
            if (_chapters.isNotEmpty) ...[
              Text(
                'Chapitres de l\'épisode',
                style: BkoTheme.fontLato(
                    fontSize: 15, fontWeight: FontWeight.w900, color: textPri),
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: bgSurf,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderSub),
                ),
                child: Column(
                  children: _chapters.map((ch) {
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 4),
                        leading: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: BkoTheme.goldAccent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color:
                                    BkoTheme.goldAccent.withValues(alpha: 0.3)),
                          ),
                          child: Text(
                            ch['time']!,
                            style: BkoTheme.fontLato(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: BkoTheme.getAccent(context)),
                          ),
                        ),
                        title: Text(
                          ch['title']!,
                          style: BkoTheme.fontLato(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: textPri),
                        ),
                        trailing: Icon(Icons.play_circle_fill_rounded,
                            color: BkoTheme.getAccent(context), size: 24),
                        onTap: () => _seekToTimestamp(ch['time']!),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],

            const SizedBox(height: 48),
          ],
        ),
      ),
    ),
  );
  }

  Widget _buildActionButton({
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: BkoBounceable(
        scaleFactor: 0.92,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BkoTheme.fontLato(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: BkoTheme.getTextSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
