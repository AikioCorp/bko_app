import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../../core/widgets/bko_haptics.dart';
import '../auth/auth_controller.dart';
import 'widgets/studio_ui.dart';

class StudioPodcastScreen extends ConsumerStatefulWidget {
  final String podcastId;
  const StudioPodcastScreen({super.key, required this.podcastId});

  @override
  ConsumerState<StudioPodcastScreen> createState() =>
      _StudioPodcastScreenState();
}

class _StudioPodcastScreenState extends ConsumerState<StudioPodcastScreen> {
  Map<String, dynamic>? _podcast;
  List<dynamic> _episodes = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = ref.read(authProvider).token;
      final result = await Future.wait([
        BkoApi.get('/creator/podcasts/${widget.podcastId}', token: token),
        BkoApi.get('/creator/podcasts/${widget.podcastId}/episodes',
            token: token),
      ]);
      if (!mounted) return;
      setState(() {
        _podcast = Map<String, dynamic>.from(result[0] as Map);
        _episodes = result[1] is List ? result[1] as List : [];
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error is ApiException
              ? error.message
              : 'Impossible de charger votre émission.';
        });
      }
    }
  }

  Future<void> _open(String path) async {
    BkoHaptics.light();
    await context.push(path);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final bgObsidian = BkoTheme.getBgObsidian(context);
    final accent = BkoTheme.getAccent(context);

    final cover = _podcast?['cover']?.toString().trim() ?? '';
    final rawFormat = '${_podcast?['format'] ?? 'AUDIO_AND_VIDEO'}';
    final formatLabel = rawFormat == 'AUDIO'
        ? 'Audio'
        : rawFormat == 'VIDEO'
            ? 'Vidéo'
            : 'Audio & Vidéo';

    return Scaffold(
      backgroundColor: bgObsidian,
      appBar: AppBar(
        backgroundColor: bgObsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: const [AppHeaderActions()],
        leading: const AppBackButton(),
        title: Text(
          '${_podcast?['name'] ?? 'Mon émission'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: BkoTheme.fontPoppins(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: textPri,
          ),
        ),
      ),
      body: _loading && _podcast == null
          ? const Center(
              child: CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation(BkoTheme.goldAccent),
              ),
            )
          : RefreshIndicator(
              color: BkoTheme.goldAccent,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
                children: [
                  if (_error != null) ...[
                    StudioAlertBanner(
                      message: _error!,
                      tone: StudioBadgeTone.error,
                    ),
                    const SizedBox(height: 12),
                    StudioSecondaryButton(
                      label: 'Réessayer',
                      icon: IconsaxPlusLinear.refresh,
                      onTap: _load,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_podcast != null) ...[
                    StudioCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: cover.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: cover,
                                        width: 64,
                                        height: 64,
                                        memCacheWidth: 192,
                                        memCacheHeight: 192,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) =>
                                            _coverPlaceholder(accent),
                                      )
                                    : _coverPlaceholder(accent),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_podcast!['name'] ?? 'Émission'}',
                                      style: BkoTheme.fontPoppins(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: textPri,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        StudioStatusBadge(
                                          label: _status(_podcast!['status']),
                                          tone: StudioStatusBadge.toneForStatus(
                                            _podcast!['status'],
                                          ),
                                        ),
                                        StudioStatusBadge(
                                          label: formatLabel,
                                          tone: StudioBadgeTone.neutral,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if ('${_podcast!['description'] ?? ''}'
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              '${_podcast!['description']}',
                              style: BkoTheme.fontPoppins(
                                fontSize: 13,
                                color: textSec,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    StudioPrimaryButton(
                      label: 'Ajouter un épisode',
                      icon: IconsaxPlusLinear.add_circle,
                      onTap: () => _open(
                        '/studio/episodes/new?podcastId=${widget.podcastId}',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: StudioSecondaryButton(
                            label: 'Flux RSS',
                            icon: IconsaxPlusLinear.routing,
                            onTap: () => _open(
                              '/studio/import-rss?podcastId=${widget.podcastId}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: StudioSecondaryButton(
                            label: 'Chaîne YouTube',
                            icon: IconsaxPlusLinear.video,
                            iconColor: BkoTheme.getError(context),
                            onTap: () => _open(
                              '/studio/import-youtube?podcastId=${widget.podcastId}',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    StudioSecondaryButton(
                      label: 'Équipe & Collaborateurs',
                      icon: IconsaxPlusLinear.people,
                      onTap: () =>
                          _open('/studio/podcasts/${widget.podcastId}/team'),
                    ),
                    const SizedBox(height: 24),
                    StudioSectionLabel('Mes épisodes (${_episodes.length})'),
                    const SizedBox(height: 10),
                    if (_episodes.isEmpty)
                      StudioCard(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              IconsaxPlusLinear.microphone_2,
                              size: 36,
                              color: textSec.withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Aucun épisode publié',
                              style: BkoTheme.fontPoppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: textPri,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Votre émission est prête à accueillir son premier épisode.',
                              textAlign: TextAlign.center,
                              style: BkoTheme.fontPoppins(
                                fontSize: 12.5,
                                color: textSec,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._episodes.map((raw) {
                        final episode =
                            raw is Map ? raw : const <String, dynamic>{};
                        final status = episode['status'];
                        final season = episode['seasonNumber'];
                        final epNum = episode['episodeNumber'];
                        final metaParts = <String>[
                          if (season != null) 'S$season',
                          if (epNum != null) 'Ép. $epNum',
                        ];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: StudioCard(
                            padding: const EdgeInsets.all(14),
                            radius: 16,
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: BkoTheme.goldAccent
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: Icon(
                                      episode['hasVideo'] == true
                                          ? IconsaxPlusLinear.video_play
                                          : IconsaxPlusLinear.play,
                                      size: 18,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${episode['title'] ?? 'Épisode'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: BkoTheme.fontPoppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: textPri,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          StudioStatusBadge(
                                            label: _status(status),
                                            tone:
                                                StudioStatusBadge.toneForStatus(
                                              status,
                                            ),
                                          ),
                                          if (metaParts.isNotEmpty)
                                            Text(
                                              metaParts.join(' • '),
                                              style: BkoTheme.fontPoppins(
                                                fontSize: 11.5,
                                                color: textSec,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _coverPlaceholder(Color accent) {
    return Container(
      width: 64,
      height: 64,
      color: BkoTheme.goldAccent.withValues(alpha: 0.14),
      child: Center(
        child: Icon(IconsaxPlusLinear.radio, color: accent, size: 28),
      ),
    );
  }

  String _status(dynamic status) =>
      const {
        'DRAFT': 'Brouillon',
        'PENDING_REVIEW': 'En attente',
        'PUBLISHED': 'Publié',
        'SCHEDULED': 'Programmé',
        'ARCHIVED': 'Archivé',
      }[status] ??
      '$status';
}
