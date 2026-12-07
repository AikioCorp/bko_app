import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_modal.dart';
import 'widgets/studio_ui.dart';

class StudioScreen extends ConsumerStatefulWidget {
  const StudioScreen({super.key});

  @override
  ConsumerState<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends ConsumerState<StudioScreen> {
  bool _loading = true;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _dashboardMetrics;
  List<dynamic> _podcasts = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchStudioData();
  }

  Future<void> _fetchStudioData() async {
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        BkoApi.get('/me/creator-profile', token: auth.token),
        BkoApi.get('/creator/podcasts', token: auth.token),
        BkoApi.get('/creator/dashboard', token: auth.token),
      ]);

      if (!mounted) return;
      setState(() {
        _profile = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : null;
        _podcasts = (results[1] as List?) ?? [];
        _dashboardMetrics = results[2] is Map
            ? Map<String, dynamic>.from(results[2] as Map)
            : null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Impossible de charger l\'espace créateur.';
        _loading = false;
      });
    }
  }

  String _initialFor(AuthState auth) {
    final display = _profile?['displayName']?.toString().trim();
    if (display != null && display.isNotEmpty) {
      return display.characters.first.toUpperCase();
    }
    final full = auth.user?['fullName']?.toString().trim();
    if (full != null && full.isNotEmpty) {
      return full.characters.first.toUpperCase();
    }
    return 'C';
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final bgObsidian = BkoTheme.getBgObsidian(context);
    final bgSurface = BkoTheme.getBgSurface(context);
    final borderSub = BkoTheme.getBorderSubtle(context);
    final accent = BkoTheme.getAccent(context);

    if (!auth.isAuthenticated) {
      return Scaffold(
        backgroundColor: bgObsidian,
        appBar: AppBar(
          actions: const [AppHeaderActions()],
          backgroundColor: bgObsidian,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: const AppBackButton(),
          title: Text(
            'Studio Créateur',
            style: BkoTheme.fontPoppins(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: textPri,
            ),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: StudioCard(
              padding: const EdgeInsets.all(24),
              radius: 22,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                      border: Border.all(color: accent.withValues(alpha: 0.35)),
                    ),
                    child: Center(
                      child: Icon(
                        IconsaxPlusLinear.microphone_2,
                        size: 30,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Rejoignez le Studio',
                    style: BkoTheme.fontPoppins(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: textPri,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Publiez vos émissions audio et vidéo, importez vos flux RSS et suivez vos statistiques en direct.',
                    textAlign: TextAlign.center,
                    style: BkoTheme.fontPoppins(
                      fontSize: 13,
                      color: textSec,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  StudioPrimaryButton(
                    label: 'Se connecter',
                    icon: IconsaxPlusLinear.login,
                    onTap: () {
                      AuthRequiredModal.show(
                        context,
                        actionTitle: 'accéder au Studio Créateur',
                        onAuthenticated: () async {
                          if (mounted) await _fetchStudioData();
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final plays30d = _dashboardMetrics?['plays30d'] ?? 0;
    final totalFollowers = _dashboardMetrics?['totalFollowers'] ?? 0;
    final episodesCount = _dashboardMetrics?['episodesCount'] ?? 0;
    final draftEpisodes = _dashboardMetrics?['draftEpisodes'] ?? 0;
    final rejected = (_dashboardMetrics?['rejected'] as List?) ?? [];
    final initial = _initialFor(auth);

    return Scaffold(
      backgroundColor: bgObsidian,
      appBar: AppBar(
        backgroundColor: bgObsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const AppBackButton(),
        title: Text(
          'Studio Créateur',
          style: BkoTheme.fontPoppins(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: textPri,
          ),
        ),
        actions: [
          const AppHeaderActions(),
          IconButton(
            tooltip: 'Actualiser',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(IconsaxPlusLinear.refresh, color: textPri, size: 20),
            onPressed: () {
              BkoHaptics.light();
              _fetchStudioData();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation(BkoTheme.goldAccent),
              ),
            )
          : RefreshIndicator(
              color: BkoTheme.goldAccent,
              onRefresh: _fetchStudioData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Profile Header Card
                    StudioCard(
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  BkoTheme.goldAccent.withValues(alpha: 0.14),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.35),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: (auth.user?['avatar'] != null &&
                                    (auth.user!['avatar'] as String)
                                        .trim()
                                        .isNotEmpty)
                                ? CachedNetworkImage(
                                    imageUrl: auth.user!['avatar'] as String,
                                    memCacheWidth: 150,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => Center(
                                      child: Text(
                                        initial,
                                        style: BkoTheme.fontPoppins(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: Text(
                                      initial,
                                      style: BkoTheme.fontPoppins(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: accent,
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
                                  _profile?['displayName'] ??
                                      auth.user?['fullName'] ??
                                      'Créateur',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: textPri,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Espace Créateur • ${_podcasts.length} émission(s)',
                                  style: BkoTheme.fontPoppins(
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

                    const SizedBox(height: 16),

                    // KPI Grid 2x2 (lisible sur tous les écrans mobiles)
                    Row(
                      children: [
                        Expanded(
                          child: _kpiCard(
                            context,
                            title: 'Écoutes (30j)',
                            value: plays30d.toString(),
                            icon: IconsaxPlusLinear.headphones,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _kpiCard(
                            context,
                            title: 'Abonnés',
                            value: totalFollowers.toString(),
                            icon: IconsaxPlusLinear.profile_2user,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _kpiCard(
                            context,
                            title: 'Épisodes publiés',
                            value: episodesCount.toString(),
                            icon: IconsaxPlusLinear.play,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _kpiCard(
                            context,
                            title: 'Brouillons',
                            value: draftEpisodes.toString(),
                            icon: IconsaxPlusLinear.document_text,
                          ),
                        ),
                      ],
                    ),

                    // Moderation feedback alert if any rejected episodes
                    if (rejected.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      StudioCard(
                        borderColor: BkoTheme.getError(context)
                            .withValues(alpha: 0.4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  IconsaxPlusLinear.warning_2,
                                  color: BkoTheme.getError(context),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Ajustements requis par la modération',
                                    style: BkoTheme.fontPoppins(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: textPri,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ...rejected.map((item) {
                              final title = item['title'] ?? 'Épisode';
                              final note = item['reviewNote'] ??
                                  'Veuillez réviser cet épisode.';
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• $title : $note',
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 12,
                                    color: textSec,
                                    height: 1.4,
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),

                    const StudioSectionLabel('Gestion du contenu'),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: _compactActionCard(
                            context,
                            title: 'Nouvelle émission',
                            subtitle: 'Créer une série',
                            icon: IconsaxPlusLinear.add_circle,
                            accentColor: accent,
                            onTap: () =>
                                context.push('/studio/podcasts/new').then((_) {
                              if (mounted) _fetchStudioData();
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _compactActionCard(
                            context,
                            title: 'Nouvel épisode',
                            subtitle: 'Publier un média',
                            icon: IconsaxPlusLinear.video_play,
                            accentColor: accent,
                            onTap: () =>
                                context.push('/studio/episodes/new').then((_) {
                              if (mounted) _fetchStudioData();
                            }),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    _actionCard(
                      context,
                      title: 'Importer via flux RSS',
                      subtitle:
                          'Synchroniser un flux externe (Spotify, Acast, RSS)',
                      icon: IconsaxPlusLinear.routing,
                      accentColor: accent,
                      onTap: () => context.push('/studio/import-rss').then((_) {
                        if (mounted) _fetchStudioData();
                      }),
                    ),
                    const SizedBox(height: 10),
                    _actionCard(
                      context,
                      title: 'Connecter une chaîne YouTube',
                      subtitle:
                          'Importer et synchroniser vos vidéos officielles',
                      icon: IconsaxPlusLinear.video,
                      accentColor: BkoTheme.getError(context),
                      onTap: () =>
                          context.push('/studio/import-youtube').then((_) {
                        if (mounted) _fetchStudioData();
                      }),
                    ),
                    const SizedBox(height: 10),
                    _actionCard(
                      context,
                      title: 'Revendiquer une émission',
                      subtitle:
                          'Demander la gestion d’une émission déjà présente',
                      icon: IconsaxPlusLinear.shield_tick,
                      accentColor: accent,
                      onTap: () => context.push('/studio/claims').then((_) {
                        if (mounted) _fetchStudioData();
                      }),
                    ),
                    const SizedBox(height: 10),
                    _actionCard(
                      context,
                      title: 'Réserver le Studio Bamako',
                      subtitle: 'Consulter les tarifs, créneaux et réservations',
                      icon: IconsaxPlusLinear.calendar_tick,
                      accentColor: BkoTheme.getSuccess(context),
                      onTap: () => context.push('/studio-tarifs'),
                    ),

                    const SizedBox(height: 24),

                    StudioSectionLabel(
                      'Mes émissions (${_podcasts.length})',
                      trailing: BkoBounceable(
                        onTap: () {
                          BkoHaptics.light();
                          context.push('/studio/podcasts/new').then((_) {
                            if (mounted) _fetchStudioData();
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '+ Créer',
                            style: BkoTheme.fontPoppins(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    if (_error != null)
                      StudioAlertBanner(
                        message: _error!,
                        tone: StudioBadgeTone.error,
                      )
                    else if (_podcasts.isEmpty)
                      StudioCard(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              IconsaxPlusLinear.radio,
                              size: 40,
                              color: textSec.withValues(alpha: 0.55),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Aucune émission pour le moment',
                              style: BkoTheme.fontPoppins(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: textPri,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Commencez par créer votre première émission ou importez un flux RSS.',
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
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _podcasts.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final pod = Map<String, dynamic>.from(
                            _podcasts[index] as Map,
                          );
                          final name = pod['name'] ?? 'Émission';
                          final rawFormat =
                              '${pod['format'] ?? 'AUDIO_AND_VIDEO'}';
                          final formatLabel = rawFormat == 'AUDIO'
                              ? 'Audio'
                              : rawFormat == 'VIDEO'
                                  ? 'Vidéo'
                                  : 'Audio & Vidéo';
                          final cover = pod['cover']?.toString() ?? '';
                          final episodeCount = pod['_count']?['episodes'] ??
                              (pod['episodes'] as List?)?.length ??
                              0;
                          final status = pod['status']?.toString();

                          return BkoBounceable(
                            onTap: () {
                              BkoHaptics.light();
                              final id = pod['id'];
                              if (id != null) {
                                context
                                    .push('/studio/podcasts/$id')
                                    .then((_) {
                                  if (mounted) _fetchStudioData();
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: bgSurface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: borderSub),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: cover.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: cover,
                                            width: 52,
                                            height: 52,
                                            memCacheWidth: 156,
                                            memCacheHeight: 156,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, __, ___) =>
                                                _coverFallback(accent),
                                          )
                                        : _coverFallback(accent),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '$name',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: BkoTheme.fontPoppins(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: textPri,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '$formatLabel • $episodeCount épisode(s)',
                                          style: BkoTheme.fontPoppins(
                                            fontSize: 11.5,
                                            color: textSec,
                                          ),
                                        ),
                                        if (status != null &&
                                            status.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          StudioStatusBadge(
                                            label: _statusLabel(status),
                                            tone:
                                                StudioStatusBadge.toneForStatus(
                                              status,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    IconsaxPlusLinear.arrow_right_3,
                                    color: textSec,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  String _statusLabel(String status) =>
      const {
        'DRAFT': 'Brouillon',
        'PENDING_REVIEW': 'En attente',
        'PUBLISHED': 'Publiée',
        'ARCHIVED': 'Archivée',
      }[status.toUpperCase()] ??
      status;

  Widget _kpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
  }) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return StudioCard(
      padding: const EdgeInsets.all(14),
      radius: 16,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: BkoTheme.goldAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Center(child: Icon(icon, size: 18, color: accent)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: textPri,
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(fontSize: 11, color: textSec),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _compactActionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return BkoBounceable(
      onTap: () {
        BkoHaptics.light();
        onTap();
      },
      child: StudioCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(child: Icon(icon, color: accentColor, size: 20)),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: textPri,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(fontSize: 11.5, color: textSec),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return BkoBounceable(
      onTap: () {
        BkoHaptics.light();
        onTap();
      },
      child: StudioCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(child: Icon(icon, color: accentColor, size: 20)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: BkoTheme.fontPoppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: textPri,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: BkoTheme.fontPoppins(fontSize: 11.5, color: textSec),
                  ),
                ],
              ),
            ),
            Icon(IconsaxPlusLinear.arrow_right_3, size: 16, color: textSec),
          ],
        ),
      ),
    );
  }

  Widget _coverFallback(Color accent) => Container(
        width: 52,
        height: 52,
        color: BkoTheme.goldAccent.withValues(alpha: 0.14),
        child: Center(
          child: Icon(IconsaxPlusLinear.radio, color: accent, size: 22),
        ),
      );
}
