import 'dart:math' as math;
import '../../core/widgets/episode_publication_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/network/bko_api.dart';
import '../../core/network/bko_telemetry.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/utils/html_entity_decoder.dart';
import '../auth/auth_controller.dart';
import '../downloads/download_manager.dart';
import '../player/full_audio_player_sheet.dart';
import '../shell/shell_providers.dart';
import 'widgets/hero_banner_slider.dart';
import 'widgets/bko_app_header.dart';
import 'widgets/episode_list_item.dart';
import 'widgets/episode_actions_sheet.dart';
import 'widgets/quick_shows_grid.dart';
import 'widgets/stacked_episodes_carousel.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/equalizer_loader.dart';
import '../../core/widgets/skeleton_loaders.dart';
import '../notifications/services/notification_destination_handler.dart';
import '../clips/providers/clips_providers.dart';
import '../clips/widgets/clips_home_section.dart';
import 'home_providers.dart';
import 'recommendation_providers.dart';
import '../../core/local_discovery.dart';
import 'widgets/interest_prompt.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _filterMode = 'ALL';
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(homeDataProvider.notifier).fetchInitial();
      NotificationDestinationHandler.consumePending(context, ref: ref);
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_filterMode == 'SHOWS') return;
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 400) {
      ref.read(homeDataProvider.notifier).fetchMoreFeed();
    }
  }

  List<dynamic> _asList(dynamic value) {
    if (value is List) return List<dynamic>.from(value);
    if (value is Map && value['data'] is List) {
      return List<dynamic>.from(value['data'] as List);
    }
    return [];
  }

  Future<void> _handleRefresh() async {
    BkoHaptics.light();
    final currentSeed = ref.read(recommendationSessionSeedProvider);
    final nextSeed = nextRecommendationSessionSeed(currentSeed);
    ref.read(recommendationSessionSeedProvider.notifier).state = nextSeed;
    ref.read(homeRefreshNonceProvider.notifier).state++;

    ref.invalidate(trendingRecommendationsProvider);
    ref.invalidate(forYouRecommendationsProvider);
    ref.invalidate(recommendationShelvesProvider);
    ref.invalidate(homeClipsProvider);

    await Future.wait([
      ref.read(homeDataProvider.notifier).refresh(
            forceFresh: true,
            sessionSeed: nextSeed,
          ),
      ref
          .read(trendingRecommendationsProvider.future)
          .catchError((_) => <Map<String, dynamic>>[]),
      ref
          .read(forYouRecommendationsProvider.future)
          .catchError((_) => <Map<String, dynamic>>[]),
      ref
          .read(recommendationShelvesProvider.future)
          .catchError((_) => <Map<String, dynamic>>[]),
    ]);

    if (mounted) {
      BkoHaptics.select();
    }
  }

  bool _isNewAdditionsSection(Map section) {
    final id = '${section['id'] ?? ''}'.trim().toLowerCase();
    final slug = '${section['slug'] ?? ''}'.trim().toLowerCase();
    final title = '${section['title'] ?? ''}'.trim().toLowerCase();
    final key = '$id $slug';

    if (id == 'new' ||
        slug == 'latest-episodes' ||
        slug == 'new-episodes' ||
        slug == 'nouveaux-episodes' ||
        slug == 'new-additions' ||
        slug == 'nouveaux-ajouts' ||
        slug == 'nouveautes' ||
        slug == 'new-shows' ||
        slug == 'new-podcasts' ||
        slug == 'nouvelles-emissions' ||
        slug == 'latest-podcasts' ||
        slug == 'recent-podcasts') {
      return true;
    }

    if (key.contains('nouvea') ||
        key.contains('ajout') ||
        slug.startsWith('new-') ||
        slug.startsWith('latest-')) {
      return true;
    }

    return title.contains('nouveaux ajouts') ||
        title.contains('nouvel ajout') ||
        title.contains('nouveauté') ||
        title.contains('nouveaute') ||
        title.contains('nouvelles émissions') ||
        title.contains('nouvelles emissions') ||
        title.contains('nouveaux épisodes') ||
        title.contains('nouveaux episodes') ||
        title.contains('derniers ajouts') ||
        title.contains('récemment ajout') ||
        title.contains('recemment ajout');
  }

  List<T> _renewDiscoveryOrder<T>(
    List<T> items, {
    required int sessionSeed,
    required int refreshNonce,
    int salt = 0,
  }) {
    if (refreshNonce <= 0 || items.length <= 1) return items;
    final copy = List<T>.from(items);
    final firstBefore = copy.first;
    final rng = math.Random(
      (sessionSeed * 31 + refreshNonce * 7919 + salt * 997) & 0x7fffffff,
    );
    for (var i = copy.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
    if (identical(copy.first, firstBefore) && copy.length > 1) {
      final moved = copy.removeAt(0);
      copy.add(moved);
    }
    return copy;
  }

  Map<String, dynamic> _renewSectionItems(
    Map<String, dynamic> section, {
    required int sessionSeed,
    required int refreshNonce,
    int salt = 0,
  }) {
    if (refreshNonce <= 0 || _isNewAdditionsSection(section)) return section;
    final rawItems = _asList(section['items']);
    if (rawItems.length <= 1) return section;
    return {
      ...section,
      'items': _renewDiscoveryOrder(
        rawItems,
        sessionSeed: sessionSeed,
        refreshNonce: refreshNonce,
        salt: salt + '${section['slug'] ?? section['id'] ?? section['title']}'.hashCode,
      ),
    };
  }

  Future<void> _triggerPlayEpisode(Map<String, dynamic> ep,
      {Map<String, dynamic>? attribution, int? resumePositionSeconds}) async {
    if (ep['_recommendationCard'] == true) {
      final podcastSlug = '${ep['podcast']?['slug'] ?? ''}';
      final episodeSlug = '${ep['slug'] ?? ''}';
      final destination =
          '/podcasts/${Uri.encodeComponent(podcastSlug)}/episodes/${Uri.encodeComponent(episodeSlug)}';
      final token = ref.read(authProvider).token;
      try {
        final details = await BkoApi.get(destination, token: token);
        if (!mounted || ref.read(authProvider).token != token) return;
        if (details is! Map) throw const ApiException('Épisode indisponible.');
        ep = {...ep, ...Map<String, dynamic>.from(details)};
        if (BkoApi.extractAudioUrl(ep) == null &&
            BkoApi.extractVideoUrl(ep) == null) {
          context.push(destination);
          return;
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Lecture indisponible. Réessayez dans un instant.')));
        return;
      }
    }
    ref.read(localDiscoveryProvider).record(ep);
    final title = decodeHtmlEntities(ep['title'], fallback: 'Épisode');
    final podcastName = decodeHtmlEntities(
        ep['podcast']?['name'] ?? ep['showName']);
    final durationSeconds = ep['durationSeconds'] ?? 1800;
    final duration = '${(durationSeconds / 60).round()} min';
    final cover = BkoApi.extractCoverUrl(ep) ??
        '${ep['cover'] ?? ep['podcast']?['cover'] ?? ''}';
    final audioUrl = BkoApi.extractAudioUrl(ep);
    final videoUrl = BkoApi.extractVideoUrl(ep);
    final episodeId = '${ep['id'] ?? ''}';

    final downloads = ref.read(downloadProvider);
    final downloadTask = downloads.cast<DownloadTask?>().firstWhere(
          (t) => t?.episodeId == episodeId,
          orElse: () => null,
        );
    final localAudio = downloadTask?.status == DownloadStatus.completed
        ? downloadTask?.localPath
        : null;

    final batchId = attribution?['batchId']?.toString();
    final sectionId = attribution?['sectionId']?.toString();
    final sectionSlug = attribution?['sectionSlug']?.toString();

    final hasAudioTrack = audioUrl != null || localAudio != null;

    final active = ref.read(activeEpisodeProvider);
    final isAlreadyPlayingThis = active.hasActiveEpisode &&
        active.episodeId == episodeId &&
        active.isPlaying;

    ref.read(activeEpisodeProvider.notifier).handlePlayOrPause(
          title: title,
          showName: podcastName,
          duration: duration,
          coverUrl: cover,
          audioUrl: localAudio ?? audioUrl,
          videoUrl: videoUrl,
          hasAudio: hasAudioTrack,
          hasVideo: videoUrl != null,
          initialPosition:
              (resumePositionSeconds != null && resumePositionSeconds > 0)
                  ? Duration(seconds: resumePositionSeconds)
                  : null,
          episodeId: episodeId,
          podcastId: '${ep['podcastId'] ?? ep['podcast']?['id'] ?? ''}',
          podcastSlug: '${ep['podcast']?['slug'] ?? ''}',
          episodeSlug: '${ep['slug'] ?? ''}',
          batchId: batchId,
          sectionId: sectionId,
          sectionSlug: sectionSlug,
        );

    if (!isAlreadyPlayingThis && mounted) {
      FullAudioPlayerSheet.show(context);
    }

    if (batchId != null) {
      BkoTelemetryService().trackInteraction(
        batchId: batchId,
        sectionId: sectionId ?? 'section',
        sectionSlug: sectionSlug ?? 'unknown',
        targetType: 'EPISODE',
        targetId: episodeId,
        action: 'PLAY_START',
        token: ref.read(authProvider).token,
      );
    }
  }

  // ignore: unused_element
  void _openUserProfileModal(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bg = BkoTheme.getBgSurface(context);
        final border = BkoTheme.getBorderSubtle(context);
        final textPri = BkoTheme.getTextPrimary(context);
        final textSec = BkoTheme.getTextSecondary(context);
        final currentSetting = ref.read(themeSettingProvider);

        return Container(
          margin: const EdgeInsets.only(top: 40),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: textSec.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: BkoTheme.getBgSurfaceElevated(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BkoTheme.getBgSurface(context),
                        border:
                            Border.all(color: BkoTheme.goldAccent, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          ref
                                  .read(authProvider)
                                  .user?['fullName']
                                  ?.toString()
                                  .substring(0, 1)
                                  .toUpperCase() ??
                              'A',
                          style: BkoTheme.fontLato(
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                            color: BkoTheme.getAccent(context),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ref.read(authProvider).user?['fullName'] ??
                                'Auditeur Bamako',
                            style: BkoTheme.fontLato(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: textPri,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ref.read(authProvider).user?['email'] ??
                                'Membre Bamako Podcast',
                            style: BkoTheme.fontLato(
                              fontSize: 12,
                              color: textSec,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'COMPTE & PRÉFÉRENCES',
                  style: BkoTheme.fontLato(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: textSec,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildMenuRow(
                  context,
                  IconsaxPlusLinear.user,
                  'Mon Profil & Compte',
                  'Gérer vos informations personnelles', () {
                context.pop();
                context.go('/profile');
              }),
              _buildMenuRow(context, IconsaxPlusLinear.microphone_2,
                  'Studio Créateur', 'Publier et administrer vos podcasts', () {
                context.pop();
                context.push('/studio');
              }),
              _buildMenuRow(context, IconsaxPlusLinear.bookmark,
                  'Bibliothèque & Favoris', 'Retrouver vos sauvegardes', () {
                context.pop();
                context.go('/library');
              }),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'THÈME D\'AFFICHAGE',
                  style: BkoTheme.fontLato(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: textSec,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: BkoTheme.getBgSurfaceElevated(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Expanded(
                        child: _buildThemeSegment(context, 'Système',
                            AppThemeSetting.system, currentSetting)),
                    Expanded(
                        child: _buildThemeSegment(context, 'Clair',
                            AppThemeSetting.light, currentSetting)),
                    Expanded(
                        child: _buildThemeSegment(context, 'Sombre',
                            AppThemeSetting.dark, currentSetting)),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Divider(color: border, height: 1),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Icon(IconsaxPlusLinear.info_circle,
                        size: 18, color: textSec),
                    const SizedBox(width: 10),
                    Text('Aide & Support',
                        style: BkoTheme.fontLato(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: textPri)),
                    const Spacer(),
                    Icon(IconsaxPlusLinear.arrow_right_3,
                        size: 14, color: textSec),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Builder(
                  builder: (context) {
                    final errColor = Theme.of(context).colorScheme.error;
                    return TextButton.icon(
                      onPressed: () {
                        context.pop();
                        ref.read(authProvider.notifier).logout();
                      },
                      icon: Icon(IconsaxPlusLinear.logout,
                          size: 18, color: errColor),
                      label: Text('Se déconnecter',
                          style: BkoTheme.fontLato(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: errColor)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        backgroundColor: errColor.withValues(alpha: 0.1),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(height: bottomInset + 24),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMenuRow(BuildContext context, IconData icon, String title,
      String subtitle, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurfaceElevated(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: BkoTheme.getBorderSubtle(context)),
              ),
              child: Icon(icon, color: BkoTheme.getAccent(context), size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: BkoTheme.fontLato(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: BkoTheme.getTextPrimary(context))),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: BkoTheme.fontLato(
                          fontSize: 11.5,
                          color: BkoTheme.getTextSecondary(context))),
                ],
              ),
            ),
            Icon(IconsaxPlusLinear.arrow_right_3,
                color: BkoTheme.getTextSecondary(context), size: 14),
          ],
        ),
      ),
    );
  }

  Widget _buildThemeSegment(BuildContext context, String label,
      AppThemeSetting mode, AppThemeSetting current) {
    final isSelected = current == mode;
    return GestureDetector(
      onTap: () {
        ref.read(themeSettingProvider.notifier).setThemeSetting(mode);
        context.pop();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? BkoTheme.goldAccent : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: BkoTheme.fontLato(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
            color: isSelected
                ? BkoTheme.darkBgObsidian
                : BkoTheme.getTextSecondary(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgSurf = BkoTheme.getBgSurface(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    final authState = ref.watch(authProvider);
    final isAuthenticated = authState.isAuthenticated;
    final local = ref.watch(localDiscoveryProvider);
    final homeState = ref.watch(homeDataProvider);
    final remoteTrending =
        ref.watch(trendingRecommendationsProvider).asData?.value ?? [];
    final remoteForYou =
        ref.watch(forYouRecommendationsProvider).asData?.value ?? [];
    final remoteShelves =
        ref.watch(recommendationShelvesProvider).asData?.value ?? const [];
    final data = homeState.homeData ?? {};
    final categories = homeState.categories;
    final historyData = isAuthenticated ? homeState.historyData : const [];

    if (homeState.isLoading && !homeState.hasData) {
      return Scaffold(
        backgroundColor: BkoTheme.getBgObsidian(context),
        body: const Column(
          children: [
            BkoAppHeader(),
            Expanded(child: BkoHomeSkeleton()),
          ],
        ),
      );
    }

    if (!homeState.hasData && homeState.error != null) {
      return Scaffold(
        backgroundColor: BkoTheme.getBgObsidian(context),
        body: Column(
          children: [
            const BkoAppHeader(),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(IconsaxPlusLinear.wifi_square,
                          size: 52, color: BkoTheme.getAccent(context)),
                      const SizedBox(height: 16),
                      Text(
                        'Impossible de charger les données',
                        textAlign: TextAlign.center,
                        style: BkoTheme.fontPoppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: textPri,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        homeState.error ??
                            'Veuillez vérifier votre connexion internet.',
                        textAlign: TextAlign.center,
                        style: BkoTheme.fontLato(
                          fontSize: 13,
                          color: textSec,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: () =>
                            ref.read(homeDataProvider.notifier).refresh(),
                        icon: const Icon(IconsaxPlusLinear.refresh_2, size: 16),
                        label: const Text('Réessayer'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: BkoTheme.goldAccent,
                          foregroundColor: BkoTheme.darkBgObsidian,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final heroEpisode = data['heroEpisode'];
    final rawHeroSlides = _asList(data['heroSlides']);
    final latestEpisodesRaw = _asList(data['latestEpisodes']);
    final dynamicSections = _asList(data['sections']);

    // Build heroSlides with fallbacks matching web HeroBanner logic
    final List<dynamic> heroSlides = rawHeroSlides.isNotEmpty
        ? rawHeroSlides
        : [
            if (heroEpisode != null)
              {'kind': 'featured', 'label': 'À la une', 'episode': heroEpisode},
            ...latestEpisodesRaw.take(4).map((ep) =>
                {'kind': 'latest', 'label': 'Nouveauté', 'episode': ep}),
          ];

    final contentSections = dynamicSections
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .where((s) =>
            s['slug'] != 'continue-listening' && s['type'] != 'RESUME_GRID')
        .toList();
    final episodeSections = contentSections
        .where((s) => !_isPodcastSection(s))
        .where((s) => _asList(s['items']).any(_matchesEpisode))
        .toList();
    final showSections = contentSections.where(_isPodcastSection).toList();
    final trending = remoteTrending.where(_matchesEpisode).toList();
    bool isTrending(Map section) =>
        section['slug'] == 'trending' ||
        section['id'] == 'trending' ||
        section['title'] == 'Tendances';
    if (trending.isNotEmpty) {
      final index = episodeSections.indexWhere(isTrending);
      final section = <String, dynamic>{
        'id': 'trending',
        'slug': 'trending',
        'title': 'Tendances',
        'type': 'EPISODE_ROW',
        'items': trending,
      };
      if (index >= 0) {
        episodeSections[index] = section;
      } else {
        episodeSections.add(section);
      }
    }
    final latestEpisodes = latestEpisodesRaw.where(_matchesEpisode).toList();
    final serverFeed = homeState.feedItems.isNotEmpty
        ? homeState.feedItems
        : _asList(data['feed']?['items']).isNotEmpty
            ? _asList(data['feed']['items'])
            : _asList(data['feedEpisodes']);
    final filteredFeed = serverFeed.where(_matchesEpisode).toList();
    final feedEpisodes =
        filteredFeed.isNotEmpty ? filteredFeed : latestEpisodes;
    final resumeSections = isAuthenticated
        ? dynamicSections
            .where((s) =>
                s is Map &&
                (s['slug'] == 'continue-listening' ||
                    s['type'] == 'RESUME_GRID'))
            .toList()
        : const <dynamic>[];
    final resumeCandidates = isAuthenticated
        ? [
            ...resumeSections.expand((s) => _asList(s['items'])),
            ..._asList(data['continueListening']),
            ...historyData,
          ]
        : const <dynamic>[];
    final resumeIds = <String>{};
    final resumeItems = resumeCandidates.where(_matchesEpisode).where((item) {
      final id = _episode(item)['id']?.toString();
      return id == null || resumeIds.add(id);
    }).toList();
    final hasLocalSignals =
        local.interests.isNotEmpty || local.recent.isNotEmpty;
    final isPersonalizedMode = isAuthenticated || hasLocalSignals;

    // Pour un invité sans historique, mettre Tendances en avant en premier
    if (!isPersonalizedMode) {
      final trendingIdx = episodeSections.indexWhere(isTrending);
      if (trendingIdx > 0) {
        final trendingSec = episodeSections.removeAt(trendingIdx);
        episodeSections.insert(0, trendingSec);
      }
    }

    final candidates = [
      ...heroSlides,
      ...episodeSections.expand((section) => _asList(section['items'])),
      ...serverFeed,
      ...latestEpisodesRaw,
    ].where(_matchesEpisode).toList();
    final recentIds = local.recent.map((ep) => ep['id']).toSet();
    final remotePersonalized = isPersonalizedMode
        ? remoteForYou
            .where(_matchesEpisode)
            .where((ep) => !recentIds.contains(ep['id']))
            .toList()
        : const <Map<String, dynamic>>[];
    final personalized = !isPersonalizedMode
        ? const <Map<String, dynamic>>[]
        : (remotePersonalized.isNotEmpty
            ? remotePersonalized
            : local.rank(candidates).take(6).toList());
    final seed = local.lastListened ??
        (resumeItems.isNotEmpty ? _episode(resumeItems.first) : null);
    final related = seed == null
        ? <Map<String, dynamic>>[]
        : local.because(candidates, seed);
    final seedPodcast = seed?['podcast'];
    final seedName = seedPodcast is Map ? '${seedPodcast['name'] ?? ''}' : '';
    final existingSectionTitles = {
      ...episodeSections.map((s) => '${s['title'] ?? ''}'.trim().toLowerCase()),
      ...showSections.map((s) => '${s['title'] ?? ''}'.trim().toLowerCase()),
    };
    final dynamicRecommendationShelves = remoteShelves.where((shelf) {
      final titleKey = '${shelf['title'] ?? ''}'.trim().toLowerCase();
      if (titleKey.isEmpty || existingSectionTitles.contains(titleKey)) {
        return false;
      }
      final podcastRow = _isPodcastSection(shelf);
      if (_filterMode == 'SHOWS' && !podcastRow) return false;
      if ((_filterMode == 'AUDIO' || _filterMode == 'VIDEO') && podcastRow) {
        return false;
      }
      return _asList(shelf['items']).any((i) =>
          i is Map &&
          (podcastRow
              ? i['podcast'] is Map && local.allows(i)
              : _matchesEpisode(i)));
    }).toList();
    final hasRemoteBecauseShelf = dynamicRecommendationShelves.any((shelf) {
      final title = '${shelf['title'] ?? ''}'.toLowerCase();
      final slug = '${shelf['slug'] ?? shelf['kind'] ?? ''}'.toLowerCase();
      return title.startsWith('parce que tu as écouté') ||
          slug.contains('because');
    });
    final matchingHero = isPersonalizedMode && personalized.isNotEmpty
        ? personalized.map((item) => {'episode': _episode(item)}).toList()
        : heroSlides.where(_matchesEpisode).toList();
    final baseHero = matchingHero.isNotEmpty
        ? matchingHero
        : feedEpisodes
            .take(4)
            .map((item) => {'episode': _episode(item)})
            .toList();
    final sessionSeed = ref.watch(recommendationSessionSeedProvider);
    final refreshNonce = ref.watch(homeRefreshNonceProvider);
    final filteredHero = _renewDiscoveryOrder(
      baseHero,
      sessionSeed: sessionSeed,
      refreshNonce: refreshNonce,
      salt: 11,
    );
    final heroTitle = isPersonalizedMode ? 'Pour toi' : 'À la une';
    final showResumeSection =
        isAuthenticated && resumeItems.isNotEmpty && _filterMode != 'SHOWS';
    final quickShows = _collectQuickShows(
      excludedResumeItems: showResumeSection ? resumeItems : const [],
      local: local,
      showSections: showSections,
      dynamicShelves: dynamicRecommendationShelves,
      personalizedEpisodes: personalized,
      episodeCandidates: candidates,
      sessionSeed: sessionSeed,
      refreshNonce: refreshNonce,
    );

    // Extraire les sections « Nouveaux ajouts / Nouveautés » (émissions & épisodes)
    // pour les remonter tout en haut de l'accueil, juste après la grille rapide et « Reprendre ».
    final newShowSections = <Map<String, dynamic>>[];
    final remainingShowSections = <Map<String, dynamic>>[];
    for (final s in showSections) {
      if (_isNewAdditionsSection(s)) {
        newShowSections.add(s);
      } else {
        remainingShowSections.add(s);
      }
    }

    final latestPodcastsRaw = _asList(
      data['latestPodcasts'] ?? data['newPodcasts'] ?? data['recentPodcasts'],
    );
    if (newShowSections.isEmpty && latestPodcastsRaw.isNotEmpty) {
      final normalizedPodcasts = latestPodcastsRaw
          .whereType<Map>()
          .map((p) => p['podcast'] is Map
              ? Map<String, dynamic>.from(p)
              : {'podcast': Map<String, dynamic>.from(p)})
          .where((item) => local.allows(item))
          .toList();
      if (normalizedPodcasts.isNotEmpty) {
        newShowSections.add({
          'id': 'new-additions',
          'slug': 'nouveaux-ajouts',
          'title': 'Nouveaux ajouts',
          'type': 'PODCAST_ROW',
          'items': normalizedPodcasts,
        });
      }
    }

    final newEpisodeSections = <Map<String, dynamic>>[];
    final remainingEpisodeSections = <Map<String, dynamic>>[];
    for (final s in episodeSections) {
      if (_isNewAdditionsSection(s)) {
        newEpisodeSections.add(s);
      } else {
        remainingEpisodeSections.add(s);
      }
    }
    if (newEpisodeSections.isEmpty && latestEpisodes.isNotEmpty) {
      newEpisodeSections.add({
        'id': 'latest-episodes',
        'slug': 'latest-episodes',
        'title': 'Nouveaux épisodes',
        'type': 'EPISODE_ROW',
        'items': latestEpisodes,
      });
    }

    final promotedDynamicNewSections = <Map<String, dynamic>>[];
    final remainingDynamicShelves = <Map<String, dynamic>>[];
    for (final shelf in dynamicRecommendationShelves) {
      if (_isNewAdditionsSection(shelf)) {
        promotedDynamicNewSections.add(shelf);
      } else {
        remainingDynamicShelves.add(shelf);
      }
    }

    final topNewSections = <Map<String, dynamic>>[
      ...newShowSections,
      ...newEpisodeSections,
      ...promotedDynamicNewSections,
    ];

    final refreshedEpisodeSections = [
      for (var i = 0; i < remainingEpisodeSections.length; i++)
        _renewSectionItems(
          remainingEpisodeSections[i],
          sessionSeed: sessionSeed,
          refreshNonce: refreshNonce,
          salt: 100 + i,
        ),
    ];
    final refreshedDynamicShelves = [
      for (var i = 0; i < remainingDynamicShelves.length; i++)
        _renewSectionItems(
          remainingDynamicShelves[i],
          sessionSeed: sessionSeed,
          refreshNonce: refreshNonce,
          salt: 200 + i,
        ),
    ];
    final refreshedShowSections = [
      for (var i = 0; i < remainingShowSections.length; i++)
        _renewSectionItems(
          remainingShowSections[i],
          sessionSeed: sessionSeed,
          refreshNonce: refreshNonce,
          salt: 300 + i,
        ),
    ];

    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      body: Column(
        children: [
          BkoAppHeader(
            filters: Row(children: [
              _buildFilterBtn('Tout', 'ALL'),
              const SizedBox(width: 20),
              _buildFilterBtn('Audio', 'AUDIO'),
              const SizedBox(width: 20),
              _buildFilterBtn('Vidéo', 'VIDEO'),
              const SizedBox(width: 20),
              _buildFilterBtn('Émissions', 'SHOWS'),
            ]),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                handleShellScrollNotification(notification, ref);
                // Carousels and horizontal shelves must never collapse the
                // page header, including their automatic page animations.
                if (notification.metrics.axis != Axis.vertical ||
                    notification.depth != 0) {
                  return false;
                }
                if (notification is ScrollUpdateNotification) {
                  if (notification.dragDetails == null) return false;
                  final delta = notification.scrollDelta ?? 0.0;
                  final pixels = notification.metrics.pixels;
                  if (pixels <= 10) {
                    if (ref.read(homeHeaderCollapsedProvider)) {
                      ref.read(homeHeaderCollapsedProvider.notifier).state =
                          false;
                    }
                  } else if (delta > 2.5 && pixels > 25) {
                    if (!ref.read(homeHeaderCollapsedProvider)) {
                      ref.read(homeHeaderCollapsedProvider.notifier).state =
                          true;
                    }
                  } else if (delta < -2.5) {
                    if (ref.read(homeHeaderCollapsedProvider)) {
                      ref.read(homeHeaderCollapsedProvider.notifier).state =
                          false;
                    }
                  }
                } else if (notification is UserScrollNotification) {
                  if (notification.direction == ScrollDirection.forward) {
                    if (ref.read(homeHeaderCollapsedProvider)) {
                      ref.read(homeHeaderCollapsedProvider.notifier).state =
                          false;
                    }
                  } else if (notification.direction ==
                          ScrollDirection.reverse &&
                      notification.metrics.pixels > 25) {
                    if (!ref.read(homeHeaderCollapsedProvider)) {
                      ref.read(homeHeaderCollapsedProvider.notifier).state =
                          true;
                    }
                  }
                }
                return false;
              },
              child: RefreshIndicator(
                key: const Key('home_refresh_indicator'),
                color: BkoTheme.goldAccent,
                onRefresh: _handleRefresh,
                child: SingleChildScrollView(
                  key: const Key('home_scroll_view'),
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      if (!isAuthenticated || resumeItems.isEmpty)
                        InterestPrompt(categories: categories),
                      if (categories.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          removeBottom: true,
                          child: SingleChildScrollView(
                            key: const Key('home_categories_bar'),
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _categoryChip('Tous les thèmes', 'all',
                                    homeState.selectedCategory == 'all'),
                                ...categories.map((cat) {
                                  final slug =
                                      (cat['slug'] ?? cat['id'] ?? cat['name'])
                                          .toString();
                                  return _categoryChip(
                                      '${cat['name']}',
                                      slug,
                                      homeState.selectedCategory == slug ||
                                          homeState.selectedCategory ==
                                              cat['id']?.toString());
                                }),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (quickShows.length >= 2 &&
                          (_filterMode == 'ALL' || _filterMode == 'SHOWS'))
                        QuickShowsGrid(
                          shows: quickShows,
                          onTapShow: (show) {
                            ref.read(localDiscoveryProvider).record({
                              'podcast': show,
                              'id': 'podcast:${show['id'] ?? show['slug']}'
                            });
                            context.push('/podcasts/${show['slug'] ?? ''}');
                          },
                        ),
                      if (isAuthenticated &&
                          resumeItems.isNotEmpty &&
                          _filterMode != 'SHOWS')
                        _buildResumeGrid(
                            resumeItems,
                            resumeSections.isEmpty
                                ? null
                                : _sectionDedicatedDestination(
                                    resumeSections.first, 'EPISODE_ROW')),
                      // Nouveautés / Nouveaux ajouts (émissions et épisodes récents)
                      // remontés tout en haut de l'accueil pour être visibles immédiatement.
                      if (topNewSections.isNotEmpty)
                        Column(
                          key: const Key('home_new_additions_section'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: topNewSections.map(_buildShelf).toList(),
                        ),
                      if (filteredHero.isNotEmpty &&
                          _filterMode != 'SHOWS') ...[
                        _sectionHeading(heroTitle, null),
                        const SizedBox(height: 8),
                        HeroBannerSlider(
                          slides: filteredHero,
                          refreshToken: refreshNonce,
                          onPlay: (ep) => _triggerPlayEpisode(ep),
                          onOpen: (slide) {
                            final ep = slide['episode'] is Map
                                ? Map<String, dynamic>.from(
                                    slide['episode'] as Map)
                                : slide;
                            ref.read(localDiscoveryProvider).record(ep);
                            final route =
                                HeroBannerSlider.resolveDetailRoute(slide);
                            if (route != null && route.isNotEmpty) {
                              context.push(route);
                            }
                          },
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (_filterMode != 'SHOWS' &&
                          !hasRemoteBecauseShelf &&
                          related.isNotEmpty &&
                          seedName.isNotEmpty)
                        _buildShelf({
                          'title': 'Parce que tu as écouté $seedName',
                          'type': 'EPISODE_ROW',
                          'items': related,
                        }),
                      if (_filterMode != 'SHOWS')
                        ...refreshedEpisodeSections.map(_buildShelf),
                      // Rangées dynamiques intelligentes (Parce que tu as écouté…,
                      // Les auditeurs écoutent aussi…, Selon le moment) en complément
                      // des sections existantes, toujours AU-DESSUS du flux infini.
                      if (refreshedDynamicShelves.isNotEmpty)
                        ...refreshedDynamicShelves.map(_buildShelf),

                      // Émissions placées AU-DESSUS du flux infini pour rester toujours accessibles.
                      if (_filterMode == 'ALL' || _filterMode == 'SHOWS')
                        ...(_filterMode == 'SHOWS'
                                ? refreshedShowSections
                                : refreshedShowSections.take(1))
                            .map(_buildShelf),

                      // Rubrique Clips (vidéos courtes verticales 9:16), juste après Top Émissions.
                      if (_filterMode == 'ALL' || _filterMode == 'VIDEO')
                        const ClipsHomeSection(),
                      if (_filterMode == 'SHOWS' &&
                          showSections.isEmpty &&
                          newShowSections.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 24),
                          child: Text('Découvrez toutes les émissions.',
                              style: BkoTheme.fontLato(color: textSec)),
                        ),
                      if (_filterMode == 'SHOWS')
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: _buildDiscoverMoreButton(
                                '/explore?view=podcasts')),

                      // CTA Studio placé AU-DESSUS du flux infini pour ne jamais être bloqué en bas.
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 16),
                        decoration: BoxDecoration(
                          color: bgSurf,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: BkoTheme.getBgSurfaceElevated(context),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Icon(IconsaxPlusLinear.microphone_2,
                                    color: BkoTheme.getAccent(context),
                                    size: 20),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Vous animez un podcast ?',
                                    style: BkoTheme.fontLato(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: textPri),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Rejoignez Bamako Podcast Studio.',
                                    style: BkoTheme.fontLato(
                                        fontSize: 11.5, color: textSec),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            BkoBounceable(
                              onTap: () {
                                BkoHaptics.light();
                                context.push('/studio');
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: BkoTheme.goldAccent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Studio',
                                  style: BkoTheme.fontLato(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: BkoTheme.darkBgObsidian),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Flux continu d'épisodes (Défilement infini) — strictement en dernière section.
                      if (feedEpisodes.isNotEmpty &&
                          _filterMode != 'SHOWS') ...[
                        const SizedBox(height: 20),
                        _sectionHeading(
                            'Derniers épisodes',
                            homeState.selectedCategory == 'all'
                                ? '/explore?view=episodes'
                                : '/explore?view=episodes&category=${homeState.selectedCategory}'),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            children: feedEpisodes.map((item) {
                              final epData =
                                  (item is Map && item['episode'] is Map)
                                      ? Map<String, dynamic>.from(
                                          item['episode'] as Map)
                                      : (item is Map
                                          ? Map<String, dynamic>.from(item)
                                          : <String, dynamic>{});
                              if (epData.isEmpty) {
                                return const SizedBox.shrink();
                              }

                              final reason = item is Map
                                  ? item['reason']?.toString()
                                  : null;
                              final attribution =
                                  (item is Map && item['attribution'] is Map)
                                      ? Map<String, dynamic>.from(
                                          item['attribution'] as Map)
                                      : null;

                              return EpisodeListItem(
                                airy: true,
                                episode: epData,
                                recommendationReason: reason,
                                onPlay: () => _triggerPlayEpisode(epData,
                                    attribution: attribution),
                              );
                            }).toList(),
                          ),
                        ),
                      ],

                      // Message si catégorie vide
                      if (!homeState.isLoading &&
                          feedEpisodes.isEmpty &&
                          homeState.selectedCategory != 'all') ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 32),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(IconsaxPlusLinear.search_status,
                                    color: textSec, size: 36),
                                const SizedBox(height: 12),
                                Text(
                                  'Aucun épisode disponible pour la thématique "${homeState.selectedCategory}".',
                                  textAlign: TextAlign.center,
                                  style: BkoTheme.fontLato(
                                      fontSize: 13,
                                      color: textSec,
                                      fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 16),
                                BkoBounceable(
                                  onTap: () {
                                    BkoHaptics.light();
                                    ref
                                        .read(homeDataProvider.notifier)
                                        .selectCategory('all');
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 18, vertical: 9),
                                    decoration: BoxDecoration(
                                      color: BkoTheme.goldAccent,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      'Tout explorer',
                                      style: BkoTheme.fontLato(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: BkoTheme.darkBgObsidian),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // Indicateur d'erreur avec bouton Réessayer
                      if (homeState.feedError != null &&
                          _filterMode != 'SHOWS') ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 20, horizontal: 16),
                          child: Center(
                            child: Column(
                              children: [
                                Text(
                                  homeState.feedError!,
                                  style: BkoTheme.fontLato(
                                      fontSize: 12,
                                      color:
                                          Theme.of(context).colorScheme.error,
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 10),
                                BkoBounceable(
                                  onTap: () => ref
                                      .read(homeDataProvider.notifier)
                                      .fetchMoreFeed(),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 8),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: BkoTheme.goldAccent),
                                    ),
                                    child: Text(
                                      'Réessayer',
                                      style: BkoTheme.fontLato(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: BkoTheme.getAccent(context)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // Indicateur de chargement ou fin de flux
                      if (homeState.isLoadingMore &&
                          _filterMode != 'SHOWS') ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: EqualizerLoader(
                              bars: 4,
                              size: 22,
                              color: BkoTheme.goldAccent,
                            ),
                          ),
                        ),
                      ] else if (!homeState.hasMore &&
                          feedEpisodes.isNotEmpty &&
                          _filterMode != 'SHOWS') ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              'Vous êtes à jour dans le catalogue.',
                              style: BkoTheme.fontLato(
                                  fontSize: 11.5, color: textSec),
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 120),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _episode(dynamic item) {
    if (item is! Map) return {};
    return Map<String, dynamic>.from(
        item['episode'] is Map ? item['episode'] : item);
  }

  bool _matchesEpisode(dynamic item) {
    final ep = _episode(item);
    if (ep.isEmpty || ep['title'] == null) return false;
    if (!ref.read(localDiscoveryProvider).allows(ep)) return false;
    if (_filterMode == 'VIDEO') return BkoApi.extractVideoUrl(ep) != null;
    if (_filterMode == 'AUDIO') return BkoApi.extractVideoUrl(ep) == null;
    return true;
  }

  Widget _categoryChip(String label, String slug, bool selected) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Semantics(
          selected: selected,
          button: true,
          child: BkoBounceable(
            onTap: () =>
                ref.read(homeDataProvider.notifier).selectCategory(slug),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? BkoTheme.goldAccent
                      : BkoTheme.getBgSurface(context),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: selected
                        ? BkoTheme.goldAccent
                        : BkoTheme.getBorderSubtle(context),
                  ),
                ),
                child: Center(
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    textHeightBehavior: const TextHeightBehavior(
                      applyHeightToFirstAscent: true,
                      applyHeightToLastDescent: true,
                    ),
                    style: BkoTheme.fontLato(
                      fontSize: 12.5,
                      height: 1.25,
                      fontWeight:
                          selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected
                          ? BkoTheme.onBrand
                          : BkoTheme.getTextSecondary(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _sectionHeading(String title, String? destination,
          {String? subtitle}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: BkoTheme.fontPoppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                      color: BkoTheme.getTextPrimary(context))),
              if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(subtitle.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontLato(
                        fontSize: 12,
                        color: BkoTheme.getTextSecondary(context))),
              ],
            ],
          )),
          if (destination != null) _buildDiscoverMoreButton(destination),
        ]),
      );

  Widget _cover(String url, {double? size}) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: url.isEmpty
            ? SizedBox(
                width: size,
                height: size,
                child: ColoredBox(
                    color: BkoTheme.getBgSurfaceElevated(context),
                    child: Icon(IconsaxPlusLinear.microphone_2,
                        color: BkoTheme.getAccent(context))))
            : CachedNetworkImage(
                imageUrl: url,
                memCacheWidth: size == null
                    ? null
                    : (size * MediaQuery.devicePixelRatioOf(context)).round(),
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: (context, url) =>
                    Container(color: BkoTheme.getBgSurfaceElevated(context)),
                errorWidget: (context, url, error) => Container(
                    color: BkoTheme.getBgSurfaceElevated(context),
                    child: Center(
                        child: Icon(IconsaxPlusLinear.microphone_2,
                            color: BkoTheme.getAccent(context))))),
      );

  String _shelfSubtitle(Map<String, dynamic> content, bool podcastRow) {
    if (podcastRow) {
      return decodeHtmlEntities(
          content['author']?['name'] ?? content['organization']?['name'],
          fallback: 'Émission');
    }
    final name = decodeHtmlEntities(content['podcast']?['name']);
    final seconds = (content['durationSeconds'] as num?) ?? 0;
    return [
      if (name.isNotEmpty) name,
      if (seconds > 0) '${(seconds / 60).round()} min'
    ].join(' · ');
  }

  Widget _playButton(Map<String, dynamic> ep, VoidCallback onPlay,
      {bool resume = false}) {
    return Consumer(builder: (context, ref, _) {
      final playing = ref.watch(activeEpisodeProvider.select((active) =>
          active.hasActiveEpisode &&
          active.episodeId == ep['id']?.toString() &&
          active.isPlaying));
      return SizedBox(
        width: 48,
        height: 48,
        child: Center(
            child: IconButton.filled(
          tooltip: playing
              ? 'Pause'
              : resume
                  ? 'Reprendre cet épisode'
                  : 'Lire cet épisode',
          onPressed: onPlay,
          style: IconButton.styleFrom(
            backgroundColor: BkoTheme.goldAccent,
            foregroundColor: BkoTheme.onBrand,
            minimumSize: const Size(32, 32),
            maximumSize: const Size(32, 32),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          icon: Icon(playing ? IconsaxPlusBold.pause : IconsaxPlusBold.play,
              size: 15),
        )),
      );
    });
  }

  Widget _buildResumeGrid(List<dynamic> items, String? destination) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionHeading('Reprendre', destination ?? '/library'),
      const SizedBox(height: 8),
      SizedBox(
        height: 164 + 108 * scale,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: items.length,
          separatorBuilder: (_, index) => const SizedBox(width: 16),
          itemBuilder: (context, index) {
            final item = items[index];
            final ep = _episode(item);
            final position = ((item['positionSeconds'] ??
                        ep['positionSeconds'] ??
                        ep['viewer']?['progress']?['positionSeconds']) as num?)
                    ?.toInt() ??
                0;
            final duration = (ep['durationSeconds'] as num?)?.toInt() ?? 0;
            final remaining =
                ((duration - position).clamp(0, duration > 0 ? duration : 0) /
                        60)
                    .ceil();
            void play() => _triggerPlayEpisode(ep,
                resumePositionSeconds: position,
                attribution: item['attribution'] is Map
                    ? Map<String, dynamic>.from(item['attribution'])
                    : null);
            return SizedBox(
              width: 144,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onLongPress: () => EpisodeActionsSheet.show(context, ep),
                    child: Stack(children: [
                      BkoBounceable(
                        onTap: play,
                        child:
                            _cover(BkoApi.extractCoverUrl(ep) ?? '', size: 144),
                      ),
                      Positioned(
                          right: 4,
                          bottom: 4,
                          child: _playButton(ep, play, resume: true)),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Text(decodeHtmlEntities(ep['title'], fallback: 'Épisode'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontLato(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: BkoTheme.getTextPrimary(context))),
                  const SizedBox(height: 4),
                  Text(_shelfSubtitle(ep, false),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontLato(
                          fontSize: 12,
                          color: BkoTheme.getTextSecondary(context))),
                  const SizedBox(height: 4),
                  Text(duration > 0 ? '$remaining min restantes' : 'Reprendre',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontLato(
                          fontSize: 12,
                          color: BkoTheme.getTextSecondary(context))),
                  EpisodePublicationLabel(episode: ep),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: duration > 0
                          ? (position / duration).clamp(0.0, 1.0)
                          : 0,
                      minHeight: 2,
                      backgroundColor: BkoTheme.getBgSurfaceElevated(context),
                      color: BkoTheme.goldAccent,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }

  List<Map<String, dynamic>> _collectQuickShows({
    required List<dynamic> excludedResumeItems,
    required LocalDiscovery local,
    required List<Map<String, dynamic>> showSections,
    required List<Map<String, dynamic>> dynamicShelves,
    required List<Map<String, dynamic>> personalizedEpisodes,
    required List<dynamic> episodeCandidates,
    required int sessionSeed,
    int refreshNonce = 0,
  }) {
    final excludedKeys = <String>{};
    void excludeValue(dynamic raw) {
      final value = '${raw ?? ''}'.trim().toLowerCase();
      if (value.isNotEmpty) excludedKeys.add(value);
    }

    for (final item in excludedResumeItems) {
      final ep = _episode(item);
      final pod = ep['podcast'] is Map ? ep['podcast'] as Map : null;
      excludeValue(pod?['slug']);
      excludeValue(pod?['id']);
      excludeValue(decodeHtmlEntities(pod?['name']));
      excludeValue(ep['podcastSlug']);
      excludeValue(ep['podcastId']);
      excludeValue(decodeHtmlEntities(ep['showName']));
    }

    final pool = <Map<String, dynamic>>[];
    final seen = <String>{};

    void addShow(dynamic raw) {
      if (raw is! Map) return;
      final pod = Map<String, dynamic>.from(raw);
      final name = decodeHtmlEntities(pod['name']).trim();
      final slug = '${pod['slug'] ?? ''}'.trim();
      final id = '${pod['id'] ?? ''}'.trim();
      if (name.isEmpty || slug.isEmpty) return;
      final slugKey = slug.toLowerCase();
      final idKey = id.toLowerCase();
      final nameKey = name.toLowerCase();
      if (excludedKeys.contains(slugKey) ||
          (idKey.isNotEmpty && excludedKeys.contains(idKey)) ||
          excludedKeys.contains(nameKey)) {
        return;
      }
      if (!local.allows({'podcast': pod})) return;
      if (seen.add(slugKey)) {
        pool.add(pod);
      }
    }

    for (final section in showSections) {
      for (final item in _asList(section['items'])) {
        if (item is Map) {
          addShow(item['podcast'] ?? item);
        }
      }
    }
    for (final shelf in dynamicShelves) {
      for (final item in _asList(shelf['items'])) {
        if (item is Map) {
          addShow(item['podcast'] ?? _episode(item)['podcast']);
        }
      }
    }
    for (final ep in personalizedEpisodes) {
      addShow(_episode(ep)['podcast']);
    }
    for (final entry in local.recent) {
      addShow(entry['podcast']);
    }
    for (final item in episodeCandidates) {
      addShow(_episode(item)['podcast']);
    }

    if (pool.length <= 2) {
      return pool;
    }

    int gcd(int a, int b) => b == 0 ? a : gcd(b, a % b);
    int step = pool.length > 6 ? 3 : 1;
    while (step > 1 && gcd(step, pool.length) != 1) {
      step--;
    }
    final offset =
        ((sessionSeed.abs() * step) + refreshNonce) % pool.length;
    final rotated = offset == 0
        ? pool
        : [...pool.sublist(offset), ...pool.sublist(0, offset)];
    return rotated.take(6).toList();
  }

  bool _isStackedEpisodeSection(Map<String, dynamic> section) {
    final slug = '${section['slug'] ?? section['id'] ?? ''}'.toLowerCase();
    final title = '${section['title'] ?? ''}'.toLowerCase();
    return slug == 'trending' ||
        slug == 'popular-episodes' ||
        slug == 'popular' ||
        title == 'tendances' ||
        title.contains('épisodes populaires') ||
        title.contains('episodes populaires');
  }

  bool _isPodcastSection(Map<String, dynamic> section) {
    // Le type explicite prime : un épisode brut contient aussi son podcast.
    final type = section['type']?.toString();
    if (type == 'PODCAST_ROW') return true;
    if (type == 'EPISODE_ROW' || type == 'VIDEO_ROW') return false;
    final items = _asList(section['items']).whereType<Map>();
    return items.isNotEmpty &&
        items.every((i) =>
            i['episode'] == null && i['title'] == null && i['podcast'] is Map);
  }

  Widget _buildShelf(Map<String, dynamic> section) {
    final podcastRow = _isPodcastSection(section);
    if (_filterMode == 'SHOWS' && !podcastRow) return const SizedBox.shrink();
    if ((_filterMode == 'AUDIO' || _filterMode == 'VIDEO') && podcastRow) {
      return const SizedBox.shrink();
    }
    final items = _asList(section['items'])
        .where((i) =>
            i is Map &&
            (podcastRow
                ? i['podcast'] is Map &&
                    ref.read(localDiscoveryProvider).allows(i)
                : _matchesEpisode(i)))
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final isDynamicShelf = section['_dynamicShelf'] == true;
    final destination = isDynamicShelf && section['discoveryContext'] == null
        ? (podcastRow ? '/explore?view=podcasts' : '/explore?view=episodes')
        : (section['id'] != null || section['slug'] != null
            ? _sectionDedicatedDestination(
                section, podcastRow ? 'PODCAST_ROW' : 'EPISODE_ROW')
            : '/explore?view=episodes');
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    if (!podcastRow && _isStackedEpisodeSection(section)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionHeading(
          '${section['title'] ?? 'Tendances'}',
          destination,
          subtitle: section['subtitle']?.toString(),
        ),
        const SizedBox(height: 8),
        StackedEpisodesCarousel(
          items: items
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList(),
          onPlay: (ep, attribution) =>
              _triggerPlayEpisode(ep, attribution: attribution),
        ),
        const SizedBox(height: 24),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionHeading(
        '${section['title'] ?? 'À découvrir'}',
        destination,
        subtitle: section['subtitle']?.toString(),
      ),
      const SizedBox(height: 12),
      SizedBox(
          height: 144 + (podcastRow ? 68 : 104) * scale,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (context, url) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              final item = items[index] as Map;
              final content = podcastRow
                  ? Map<String, dynamic>.from(item['podcast'])
                  : _episode(item);
              final attribution = item['attribution'] is Map
                  ? Map<String, dynamic>.from(item['attribution'])
                  : null;
              final batchId = attribution?['batchId']?.toString();
              final card = Semantics(
                button: true,
                label: decodeHtmlEntities(content[podcastRow ? 'name' : 'title']),
                child: GestureDetector(
                    onLongPress: !podcastRow
                        ? () => EpisodeActionsSheet.show(context, content)
                        : null,
                    child: BkoBounceable(
                    onTap: () {
                      if (!podcastRow) {
                        _triggerPlayEpisode(content, attribution: attribution);
                      } else {
                        ref.read(localDiscoveryProvider).record({
                          'podcast': content,
                          'id': 'podcast:${content['id'] ?? content['slug']}'
                        });
                        if (attribution != null) {
                          BkoTelemetryService().trackInteraction(
                              batchId: batchId ?? '',
                              sectionId: '${section['id'] ?? ''}',
                              sectionSlug: '${section['slug'] ?? ''}',
                              targetType: 'PODCAST',
                              targetId: '${content['id'] ?? ''}',
                              action: 'CLICK',
                              token: ref.read(authProvider).token);
                        }
                        context.push('/podcasts/${content['slug'] ?? ''}');
                      }
                    },
                    child: SizedBox(
                        width: 144,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Stack(children: [
                                _cover(
                                    BkoApi.extractCoverUrl(content) ??
                                        '${content['cover'] ?? ''}',
                                    size: 144),
                                if (!podcastRow)
                                  Positioned(
                                      right: 4,
                                      bottom: 4,
                                      child: _playButton(
                                          content,
                                          () => _triggerPlayEpisode(content,
                                              attribution: attribution))),
                              ]),
                              const SizedBox(height: 12),
                              Text(
                                  decodeHtmlEntities(
                                      content[podcastRow ? 'name' : 'title']),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontLato(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: BkoTheme.getTextPrimary(context))),
                              const SizedBox(height: 4),
                              Text(_shelfSubtitle(content, podcastRow),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontLato(
                                      fontSize: 12,
                                      color:
                                          BkoTheme.getTextSecondary(context))),
                              if (!podcastRow)
                                EpisodePublicationLabel(episode: content),
                            ])))),
              );
              if (batchId == null) return card;
              return TrackedVisibilityCard(
                  batchId: batchId,
                  sectionId: '${section['id'] ?? ''}',
                  sectionSlug: '${section['slug'] ?? ''}',
                  targetType: podcastRow ? 'PODCAST' : 'EPISODE',
                  targetId: '${content['id'] ?? ''}',
                  position: (item['position'] as num?)?.toInt() ?? index,
                  reason: item['reason']?.toString(),
                  token: ref.read(authProvider).token,
                  child: card);
            },
          )),
      const SizedBox(height: 24),
    ]);
  }

  Widget _buildFilterBtn(String label, String mode) {
    final isSelected = _filterMode == mode;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    return Semantics(
      selected: isSelected,
      child: Tooltip(
        message: label,
        child: TextButton(
          onPressed: () => setState(() => _filterMode = mode),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            foregroundColor: isSelected
                ? BkoTheme.getTextPrimary(context)
                : BkoTheme.getTextSecondary(context),
            animationDuration: duration,
            textStyle: BkoTheme.fontPoppins(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, maxLines: 1),
              const SizedBox(height: 6),
              AnimatedOpacity(
                opacity: isSelected ? 1 : 0,
                duration: duration,
                curve: Curves.easeOutCubic,
                child: Container(
                  width: 24,
                  height: 3,
                  decoration: BoxDecoration(
                    color: BkoTheme.goldAccent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _sectionDedicatedDestination(Map section, String defaultType) {
    final secId = (section['id'] ?? section['slug'])?.toString() ?? '';
    final secSlug = section['slug']?.toString() ?? secId;
    final secTitle = section['title']?.toString() ?? '';
    final secSubtitle = section['subtitle']?.toString() ?? '';
    final secType = section['type']?.toString() ?? defaultType;

    final selectedCat = ref.read(homeDataProvider).selectedCategory;
    final discoveryContext = section['discoveryContext'];
    final category = selectedCat != 'all'
        ? selectedCat
        : (discoveryContext is Map
            ? discoveryContext['category']?.toString()
            : null);

    return Uri(
      path: '/discovery/sections/$secId',
      queryParameters: {
        if (secSlug.isNotEmpty) 'slug': secSlug,
        if (secTitle.isNotEmpty) 'title': secTitle,
        if (secSubtitle.isNotEmpty) 'subtitle': secSubtitle,
        'type': secType,
        if (ref.read(homeDataProvider).homeData?['batchId'] != null)
          'batchId': '${ref.read(homeDataProvider).homeData!['batchId']}',
        if (category != null && category.isNotEmpty) 'category': category,
      },
    ).toString();
  }

  Widget _buildDiscoverMoreButton(String destination) => IconButton(
        tooltip: 'Tout voir',
        onPressed: () => context.push(destination),
        icon: Icon(IconsaxPlusLinear.arrow_right_3,
            size: 20, color: BkoTheme.getTextSecondary(context)),
      );
}

/// Wrapper to safely handle impression tracking on recommendation items.
class TrackedVisibilityCard extends StatefulWidget {
  final String batchId;
  final String sectionId;
  final String sectionSlug;
  final String targetType;
  final String targetId;
  final int position;
  final String? reason;
  final String? token;
  final Widget child;

  const TrackedVisibilityCard({
    super.key,
    required this.batchId,
    required this.sectionId,
    required this.sectionSlug,
    required this.targetType,
    required this.targetId,
    required this.position,
    this.reason,
    this.token,
    required this.child,
  });

  @override
  State<TrackedVisibilityCard> createState() => _TrackedVisibilityCardState();
}

class _TrackedVisibilityCardState extends State<TrackedVisibilityCard> {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
