import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/utils/html_entity_decoder.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../../core/widgets/skeleton_loaders.dart';
import '../auth/auth_controller.dart';
import 'admin_users_screen.dart';

enum _AdminTab { overview, catalog, studio, moderation }

enum _ModerationSection { reviews, claims, reports, suggestions }

/// Tableau de bord Admin mobile de Bamako Podcast (/admin).
/// Respecte strictement les droits retournés par `GET /admin/access`
/// et se branche uniquement sur les endpoints `/admin/...` réels du backend.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  _AdminTab _activeTab = _AdminTab.overview;
  bool _initialLoaded = false;

  // --- Aperçu (KPIs) ---
  bool _loadingOverview = false;
  String? _overviewError;
  Map<String, dynamic> _dashboardMetrics = {};
  Map<String, dynamic> _overviewData = {};
  int _pendingStudioCount = 0;

  // --- Catalogue (Émissions) ---
  final _catalogSearchCtrl = TextEditingController();
  Timer? _catalogDebounce;
  bool _loadingCatalog = false;
  bool _catalogLoaded = false;
  String? _catalogError;
  String _catalogSource = '';
  int _catalogRequest = 0;
  (String, String, String, String)? _loadedQuery;
  bool _catalogOffline = false;
  final _ignoredPairs = <String>{};
  String _catalogStatusFilter = '';
  List<Map<String, dynamic>> _podcasts = [];
  Set<String> _youtubePodcastIds = {};
  final Set<String> _busyKeys = {};

  // --- Réservations Studio ---
  bool _loadingStudio = false;
  bool _studioLoaded = false;
  String? _studioError;
  String _studioStatusFilter = 'PENDING';
  List<Map<String, dynamic>> _bookings = [];

  // --- Demandes Créateurs & Modération ---
  bool _loadingModeration = false;
  bool _moderationLoaded = false;
  String? _moderationError;
  _ModerationSection _moderationSection = _ModerationSection.reviews;
  List<Map<String, dynamic>> _pendingReviewPodcasts = [];
  List<Map<String, dynamic>> _pendingReviewEpisodes = [];
  List<Map<String, dynamic>> _pendingClaims = [];
  List<Map<String, dynamic>> _openReports = [];
  List<Map<String, dynamic>> _pendingSuggestions = [];

  @override
  void dispose() {
    _catalogDebounce?.cancel();
    _catalogSearchCtrl.dispose();
    super.dispose();
  }

  List<_AdminTab> _availableTabs(Map<String, dynamic> access) {
    final tabs = <_AdminTab>[_AdminTab.overview];
    if (hasAdminPermission(access, 'catalog.view')) {
      tabs.add(_AdminTab.catalog);
    }
    if (hasAdminPermission(access, 'offers.view')) {
      tabs.add(_AdminTab.studio);
    }
    if (_canViewModeration(access)) {
      tabs.add(_AdminTab.moderation);
    }
    return tabs;
  }

  bool _canViewUsers(Map<String, dynamic> access) {
    return hasAdminPermission(access, 'users.view') ||
        hasAdminPermission(access, 'users.create') ||
        hasAdminPermission(access, 'users.edit');
  }

  bool _canViewModeration(Map<String, dynamic> access) {
    return hasAdminPermission(access, 'reviews.view') ||
        hasAdminPermission(access, 'claims.view') ||
        hasAdminPermission(access, 'moderation.view') ||
        hasAdminPermission(access, 'catalog.view');
  }

  List<_ModerationSection> _availableModerationSections(
      Map<String, dynamic> access) {
    return [
      if (hasAdminPermission(access, 'reviews.view'))
        _ModerationSection.reviews,
      if (hasAdminPermission(access, 'claims.view')) _ModerationSection.claims,
      if (hasAdminPermission(access, 'moderation.view'))
        _ModerationSection.reports,
      if (hasAdminPermission(access, 'catalog.view'))
        _ModerationSection.suggestions,
    ];
  }

  void _ensureInitialLoad(Map<String, dynamic> access) {
    if (_initialLoaded) return;
    _initialLoaded = true;
    final modSections = _availableModerationSections(access);
    if (modSections.isNotEmpty) {
      _moderationSection = modSections.first;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadOverview(access);
    });
  }

  void _switchTab(_AdminTab tab, Map<String, dynamic> access) {
    if (_activeTab == tab) return;
    BkoHaptics.selection();
    setState(() => _activeTab = tab);
    if (tab == _AdminTab.catalog && !_catalogLoaded) {
      _loadCatalog(access);
    } else if (tab == _AdminTab.studio && !_studioLoaded) {
      _loadBookings(access);
    } else if (tab == _AdminTab.moderation && !_moderationLoaded) {
      _loadModeration(access);
    }
  }

  Future<void> _refreshActiveTab(Map<String, dynamic> access) async {
    switch (_activeTab) {
      case _AdminTab.overview:
        await _loadOverview(access);
      case _AdminTab.catalog:
        await _loadCatalog(access);
      case _AdminTab.studio:
        await _loadBookings(access);
      case _AdminTab.moderation:
        await _loadModeration(access);
    }
  }

  Future<void> _loadOverview(Map<String, dynamic> access) async {
    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;

    final canDashboard = hasAdminPermission(access, 'dashboard.view');
    final canOffers = hasAdminPermission(access, 'offers.view');
    if (!canDashboard && !canOffers) return;

    if (mounted) {
      setState(() {
        _loadingOverview = true;
        _overviewError = null;
      });
    }

    try {
      final results = await Future.wait<dynamic>([
        canDashboard
            ? BkoApi.get('/admin/dashboard', token: token)
            : Future.value(null),
        canDashboard
            ? BkoApi.get('/admin/overview', token: token)
                .catchError((_) => null)
            : Future.value(null),
        canOffers
            ? BkoApi.get('/admin/studio/bookings?status=PENDING&limit=1',
                    token: token)
                .catchError((_) => null)
            : Future.value(null),
      ]);

      if (!mounted) return;
      final dash = results[0] is Map
          ? Map<String, dynamic>.from(results[0] as Map)
          : <String, dynamic>{};
      final overview = results[1] is Map
          ? Map<String, dynamic>.from(results[1] as Map)
          : <String, dynamic>{};
      final bookingsRes = results[2];
      final pendingStudio = bookingsRes is Map
          ? ((bookingsRes['total'] as num?)?.toInt() ?? 0)
          : 0;

      setState(() {
        _dashboardMetrics = dash;
        _overviewData = overview;
        _pendingStudioCount = pendingStudio;
        _loadingOverview = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _overviewError = e.toString();
        _loadingOverview = false;
      });
    }
  }

  Future<void> _loadCatalog(Map<String, dynamic> access) async {
    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;
    if (!hasAdminPermission(access, 'catalog.view')) return;

    final request = ++_catalogRequest;
    final query = (token, _catalogSearchCtrl.text.trim(), _catalogSource, _catalogStatusFilter);
    if (mounted) {
      setState(() {
        _loadingCatalog = true;
        _catalogError = null;
      });
    }

    try {
      final q = _catalogSearchCtrl.text.trim();
      final params = <String>['page=1', 'limit=30'];
      if (_catalogSource.isNotEmpty) params.add('source=$_catalogSource');
      if (q.isNotEmpty) params.add('search=${Uri.encodeQueryComponent(q)}');
      if (_catalogStatusFilter.isNotEmpty) {
        params.add('status=${Uri.encodeQueryComponent(_catalogStatusFilter)}');
      }

      final results = await Future.wait<dynamic>([
        BkoApi.get('/admin/catalog?${params.join('&')}', token: token),
        BkoApi.get('/admin/youtube/imports', token: token)
            .catchError((_) => const <dynamic>[]),
      ]);

      if (!mounted || request != _catalogRequest) return;
      final rawCatalog = results[0];
      final items = (rawCatalog is Map ? rawCatalog['items'] : rawCatalog)
              as List? ??
          const [];
      final ytList = results[1] is List ? results[1] as List : const [];
      final ytIds = <String>{};
      for (final ch in ytList) {
        if (ch is Map) {
          final pid =
              (ch['podcastId'] ?? (ch['podcast'] is Map ? ch['podcast']['id'] : null))
                  ?.toString();
          if (pid != null && pid.isNotEmpty) ytIds.add(pid);
        }
      }

      setState(() {
        _podcasts = items
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _youtubePodcastIds = ytIds;
        _loadedQuery = query;
        _catalogOffline = false;
        _catalogLoaded = true;
        _loadingCatalog = false;
      });
    } catch (e) {
      if (!mounted || request != _catalogRequest) return;
      setState(() {
        _catalogOffline = e is ApiException && e.statusCode == null && _loadedQuery == query;
        _catalogError = _catalogOffline ? null : 'Impossible de charger les émissions.';
        _loadingCatalog = false;
      });
    }
  }

  Future<void> _loadBookings(Map<String, dynamic> access) async {
    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;
    if (!hasAdminPermission(access, 'offers.view')) return;

    if (mounted) {
      setState(() {
        _loadingStudio = true;
        _studioError = null;
      });
    }

    try {
      final params = <String>['page=1', 'limit=30'];
      if (_studioStatusFilter.isNotEmpty) {
        params.add('status=${Uri.encodeQueryComponent(_studioStatusFilter)}');
      }
      final res = await BkoApi.get(
        '/admin/studio/bookings?${params.join('&')}',
        token: token,
      );
      if (!mounted) return;
      final items = (res is Map ? res['items'] : res) as List? ?? const [];
      final total = res is Map ? ((res['total'] as num?)?.toInt()) : null;
      setState(() {
        _bookings = items
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (_studioStatusFilter == 'PENDING' && total != null) {
          _pendingStudioCount = total;
        }
        _studioLoaded = true;
        _loadingStudio = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _studioError = e.toString();
        _loadingStudio = false;
      });
    }
  }

  Future<void> _loadModeration(Map<String, dynamic> access) async {
    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;

    if (mounted) {
      setState(() {
        _loadingModeration = true;
        _moderationError = null;
      });
    }

    final canReviews = hasAdminPermission(access, 'reviews.view');
    final canClaims = hasAdminPermission(access, 'claims.view');
    final canReports = hasAdminPermission(access, 'moderation.view');
    final canSuggestions = hasAdminPermission(access, 'catalog.view');

    try {
      final results = await Future.wait<dynamic>([
        canReviews
            ? BkoApi.get('/admin/reviews', token: token).catchError((_) => null)
            : Future.value(null),
        canClaims
            ? BkoApi.get('/admin/claims?status=PENDING', token: token)
                .catchError((_) => const <dynamic>[])
            : Future.value(const <dynamic>[]),
        canReports
            ? BkoApi.get('/admin/reports?page=1&limit=30', token: token)
                .catchError((_) => null)
            : Future.value(null),
        canSuggestions
            ? BkoApi.get('/admin/discovery/suggestions?status=PENDING&limit=30',
                    token: token)
                .catchError((_) => null)
            : Future.value(null),
      ]);

      if (!mounted) return;
      final reviewsMap = results[0] is Map ? results[0] as Map : const {};
      final reviewPodcasts = (reviewsMap['podcasts'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final reviewEpisodes = (reviewsMap['episodes'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final rawClaims = results[1] is List ? results[1] as List : const [];
      final claims = rawClaims
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final rawReports = results[2];
      final reportsList =
          (rawReports is Map ? rawReports['items'] : rawReports) as List? ??
              const [];
      final reports = reportsList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final rawSuggestions = results[3];
      final suggestionsList =
          (rawSuggestions is Map ? rawSuggestions['items'] : rawSuggestions)
                  as List? ??
              const [];
      final suggestions = suggestionsList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      setState(() {
        _pendingReviewPodcasts = reviewPodcasts;
        _pendingReviewEpisodes = reviewEpisodes;
        _pendingClaims = claims;
        _openReports = reports;
        _pendingSuggestions = suggestions;
        _moderationLoaded = true;
        _loadingModeration = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _moderationError = e.toString();
        _loadingModeration = false;
      });
    }
  }

  Future<void> _runBusyAction(
    String key,
    Future<void> Function() action,
  ) async {
    if (_busyKeys.contains(key)) return;
    setState(() => _busyKeys.add(key));
    try {
      await action();
    } catch (e) {
      if (mounted) {
        BkoToast.showError(
          context,
          title: 'Action impossible',
          message: e.toString(),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(key));
      }
    }
  }

  Future<void> _updatePodcastStatus(
    Map<String, dynamic> access,
    Map<String, dynamic> podcast,
    String nextStatus,
  ) async {
    final id = podcast['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final token = ref.read(authProvider).token;
    await _runBusyAction('podcast-status:$id', () async {
      await BkoApi.patch(
        '/admin/podcasts/$id',
        {'status': nextStatus},
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      final label = _podcastStatusLabel(nextStatus);
      BkoToast.showSuccess(
        context,
        title: 'Statut mis à jour',
        message: '${decodeHtmlEntities(podcast['name'])} → $label',
      );
      await _loadCatalog(access);
      _loadOverview(access);
    });
  }

  Future<void> _syncPodcastRss(Map<String, dynamic> podcast) async {
    final id = podcast['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final token = ref.read(authProvider).token;
    await _runBusyAction('podcast-rss:$id', () async {
      await BkoApi.post('/admin/podcasts/$id/rss/sync', {}, token: token);
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: 'Synchro RSS lancée',
        message: decodeHtmlEntities(podcast['name']),
      );
    });
  }

  Future<void> _syncPodcastYoutube(Map<String, dynamic> podcast) async {
    final id = podcast['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final token = ref.read(authProvider).token;
    await _runBusyAction('podcast-yt:$id', () async {
      await BkoApi.post('/admin/podcasts/$id/youtube/sync', {}, token: token);
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: 'Synchro YouTube planifiée',
        message: decodeHtmlEntities(podcast['name']),
      );
    });
  }

  Future<void> _updateBookingStatus(
    Map<String, dynamic> access,
    Map<String, dynamic> booking,
    String nextStatus, {
    bool askReason = false,
  }) async {
    final id = booking['id']?.toString() ?? '';
    if (id.isEmpty) return;
    String? note;
    if (askReason) {
      note = await _promptNoteDialog(
        title: 'Refuser / annuler la réservation',
        hint: 'Message optionnel pour le client...',
        confirmLabel: 'Confirmer l\'annulation',
        required: false,
        destructive: true,
      );
      if (note == null) return;
    }

    final token = ref.read(authProvider).token;
    await _runBusyAction('booking:$id', () async {
      await BkoApi.patch(
        '/admin/studio/bookings/$id/status',
        {
          'status': nextStatus,
          'notifyClient': true,
          if (note != null && note.trim().isNotEmpty)
            'clientReply': note.trim(),
        },
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: 'Réservation mise à jour',
        message:
            '${booking['reference'] ?? booking['contactName'] ?? ''} → ${_bookingStatusLabel(nextStatus)}',
      );
      await _loadBookings(access);
      _loadOverview(access);
    });
  }

  Future<void> _reviewItem(
    Map<String, dynamic> access, {
    required bool isPodcast,
    required Map<String, dynamic> item,
    required String decision,
  }) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    String? note;
    if (decision == 'REJECT') {
      note = await _promptNoteDialog(
        title: isPodcast ? 'Refuser l\'émission' : 'Refuser l\'épisode',
        hint: 'Expliquez au créateur ce qui doit être corrigé...',
        confirmLabel: 'Refuser',
        required: true,
        destructive: true,
      );
      if (note == null) return;
    }

    final token = ref.read(authProvider).token;
    final endpoint = isPodcast
        ? '/admin/reviews/podcasts/$id'
        : '/admin/reviews/episodes/$id';
    await _runBusyAction('review:$id', () async {
      await BkoApi.post(
        endpoint,
        {
          'decision': decision,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: decision == 'APPROVE' ? 'Contenu validé' : 'Contenu refusé',
        message: decodeHtmlEntities(item['name'] ?? item['title']),
      );
      await _loadModeration(access);
      _loadOverview(access);
    });
  }

  Future<void> _reviewClaim(
    Map<String, dynamic> access,
    Map<String, dynamic> claim,
    String status,
  ) async {
    final id = claim['id']?.toString() ?? '';
    if (id.isEmpty) return;
    String? note;
    if (status == 'REJECTED') {
      note = await _promptNoteDialog(
        title: 'Refuser la revendication',
        hint: 'Motif du refus (optionnel)...',
        confirmLabel: 'Refuser',
        required: false,
        destructive: true,
      );
      if (note == null) return;
    }

    final token = ref.read(authProvider).token;
    await _runBusyAction('claim:$id', () async {
      await BkoApi.patch(
        '/admin/claims/$id/review',
        {
          'status': status,
          if (note != null && note.trim().isNotEmpty)
            'reviewNotes': note.trim(),
        },
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: status == 'APPROVED'
            ? 'Revendication validée'
            : 'Revendication refusée',
        message: decodeHtmlEntities(claim['podcast']?['name'] ?? ''),
      );
      await _loadModeration(access);
      _loadOverview(access);
    });
  }

  Future<void> _handleReport(
    Map<String, dynamic> access,
    Map<String, dynamic> report, {
    required String status,
    String? action,
  }) async {
    final id = report['id']?.toString() ?? '';
    if (id.isEmpty) return;
    String? note;
    if (action == 'SUSPEND_TARGET') {
      note = await _promptNoteDialog(
        title: 'Retirer le contenu signalé',
        hint: 'Motif de retrait envoyé au créateur...',
        confirmLabel: 'Retirer du catalogue',
        required: false,
        destructive: true,
      );
      if (note == null) return;
    }

    final token = ref.read(authProvider).token;
    await _runBusyAction('report:$id', () async {
      await BkoApi.patch(
        '/admin/reports/$id',
        {
          'status': status,
          if (action != null) 'action': action,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: action == 'SUSPEND_TARGET'
            ? 'Contenu retiré'
            : 'Signalement traité',
        message: status == 'DISMISSED'
            ? 'Classé sans suite.'
            : 'Marqué comme résolu.',
      );
      await _loadModeration(access);
      _loadOverview(access);
    });
  }

  Future<void> _updateSuggestion(
    Map<String, dynamic> access,
    Map<String, dynamic> suggestion,
    String status,
  ) async {
    final id = suggestion['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final token = ref.read(authProvider).token;
    await _runBusyAction('suggestion:$id', () async {
      await BkoApi.patch(
        '/admin/discovery/suggestions/$id/status',
        {'status': status},
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: status == 'APPROVED'
            ? 'Proposition approuvée'
            : 'Proposition refusée',
        message: decodeHtmlEntities(suggestion['name']),
      );
      await _loadModeration(access);
    });
  }

  Future<String?> _promptNoteDialog({
    required String title,
    required String hint,
    required String confirmLabel,
    required bool required,
    bool destructive = false,
    String? initialValue,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    String? errorText;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final surfaceElevated = BkoTheme.getBgSurfaceElevated(ctx);
          final border = BkoTheme.getBorderSubtle(ctx);
          final textPri = BkoTheme.getTextPrimary(ctx);
          final textSec = BkoTheme.getTextSecondary(ctx);
          final errColor = BkoTheme.getError(ctx);
          return AlertDialog(
            backgroundColor: surfaceElevated,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: border),
            ),
            title: Text(
              title,
              style: BkoTheme.fontPoppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: textPri,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  maxLines: 3,
                  style: BkoTheme.fontPoppins(fontSize: 13.5, color: textPri),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle:
                        BkoTheme.fontPoppins(fontSize: 13, color: textSec),
                    filled: true,
                    fillColor: BkoTheme.getBgSurface(ctx),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: BkoTheme.getAccent(ctx)),
                    ),
                  ),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorText!,
                    style: BkoTheme.fontPoppins(fontSize: 12, color: errColor),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: Text(
                  'Annuler',
                  style: BkoTheme.fontPoppins(
                    fontWeight: FontWeight.w600,
                    color: textSec,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  final text = ctrl.text.trim();
                  if (required && text.isEmpty) {
                    setDialogState(
                        () => errorText = 'Un motif est obligatoire.');
                    return;
                  }
                  Navigator.of(ctx).pop(text);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: destructive
                      ? errColor
                      : BkoTheme.getPrimaryButtonBg(ctx),
                  foregroundColor: destructive
                      ? Theme.of(ctx).colorScheme.onError
                      : BkoTheme.getPrimaryButtonText(ctx),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  confirmLabel,
                  style: BkoTheme.fontPoppins(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final accessAsync = ref.watch(adminAccessProvider);
    final bg = BkoTheme.getBgObsidian(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return accessAsync.when(
      loading: () => Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          elevation: 0,
          leading: const AppBackButton(),
          title: Text(
            'Administration',
            style: BkoTheme.fontPoppins(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: textPri,
            ),
          ),
        ),
        body: Center(child: CircularProgressIndicator(color: accent)),
      ),
      error: (_, __) => _buildUnauthorizedScaffold(context),
      data: (access) {
        if (!hasAnyAdminAccess(access)) {
          return _buildUnauthorizedScaffold(context);
        }
        _ensureInitialLoad(access);

        final tabs = _availableTabs(access);
        if (!tabs.contains(_activeTab)) {
          _activeTab = tabs.first;
        }
        final isSuper = access['isSuperAdmin'] == true;
        final roles = (access['roles'] as List?)
                ?.map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList() ??
            const <String>[];
        final roleLabel = isSuper
            ? 'Super Admin'
            : (roles.isNotEmpty ? roles.first : 'Admin');

        return Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: bg,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: const AppBackButton(),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tableau de bord',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: textPri,
                  ),
                ),
                Text(
                  roleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
            ),
            actions: [
              if (_canViewUsers(access))
                IconButton(
                  tooltip: 'Utilisateurs',
                  icon: Icon(IconsaxPlusLinear.people, color: textPri, size: 21),
                  onPressed: () {
                    BkoHaptics.light();
                    context.push('/admin/users');
                  },
                ),
              IconButton(
                tooltip: 'Actualiser',
                icon: Icon(IconsaxPlusLinear.refresh, color: textSec, size: 20),
                onPressed: () {
                  BkoHaptics.light();
                  _refreshActiveTab(access);
                },
              ),
            ],
          ),
          body: Column(
            children: [
              if (tabs.length > 1) _buildTabBar(context, tabs, access),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(
                    key: ValueKey(_activeTab),
                    child: _buildTabBody(context, access),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUnauthorizedScaffold(BuildContext context) {
    final bg = BkoTheme.getBgObsidian(context);
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        leading: const AppBackButton(),
        title: Text(
          'Administration',
          style: BkoTheme.fontPoppins(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: textPri,
          ),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(IconsaxPlusLinear.lock, size: 32, color: accent),
                const SizedBox(height: 12),
                Text(
                  'Accès réservé à l\'équipe',
                  textAlign: TextAlign.center,
                  style: BkoTheme.fontPoppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textPri,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Votre compte ne dispose pas des droits d\'administration requis.',
                  textAlign: TextAlign.center,
                  style: BkoTheme.fontPoppins(
                    fontSize: 13,
                    color: textSec,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar(
    BuildContext context,
    List<_AdminTab> tabs,
    Map<String, dynamic> access,
  ) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final activeBg = BkoTheme.getActivePillBg(context);
    final activeText = BkoTheme.getActivePillText(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final moderationCount = _totalModerationPending();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.map((tab) {
            final selected = tab == _activeTab;
            final badge = switch (tab) {
              _AdminTab.studio => _pendingStudioCount,
              _AdminTab.moderation => moderationCount,
              _ => 0,
            };
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: BkoBounceable(
                onTap: () => _switchTab(tab, access),
                child: AnimatedContainer(
                  key: Key('admin_tab_${tab.name}'),
                  duration: const Duration(milliseconds: 180),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  decoration: BoxDecoration(
                    color: selected ? activeBg : surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected ? activeBg : border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _tabIcon(tab),
                        size: 16,
                        color: selected ? activeText : textSec,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _tabLabel(tab),
                        style: BkoTheme.fontPoppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? activeText : textSec,
                        ),
                      ),
                      if (badge > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? activeText.withValues(alpha: 0.16)
                                : BkoTheme.getAccent(context)
                                    .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$badge',
                            style: BkoTheme.fontPoppins(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? activeText
                                  : BkoTheme.getAccent(context),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTabBody(BuildContext context, Map<String, dynamic> access) {
    switch (_activeTab) {
      case _AdminTab.overview:
        return _buildOverviewTab(context, access);
      case _AdminTab.catalog:
        return _buildCatalogTab(context, access);
      case _AdminTab.studio:
        return _buildStudioTab(context, access);
      case _AdminTab.moderation:
        return _buildModerationTab(context, access);
    }
  }

  // ═══════════════════════════ TAB 1 : APERÇU ═══════════════════════════

  Widget _buildOverviewTab(BuildContext context, Map<String, dynamic> access) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final canDashboard = hasAdminPermission(access, 'dashboard.view');

    final overview = _dashboardMetrics['overview'] is Map
        ? Map<String, dynamic>.from(_dashboardMetrics['overview'] as Map)
        : const <String, dynamic>{};
    final alerts = (_dashboardMetrics['alerts'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final kpis = _overviewData['kpis'] is Map
        ? Map<String, dynamic>.from(_overviewData['kpis'] as Map)
        : const <String, dynamic>{};
    final pendingReview = _overviewData['pendingReview'] is Map
        ? Map<String, dynamic>.from(_overviewData['pendingReview'] as Map)
        : const <String, dynamic>{};

    final usersCount = (overview['usersCount'] as num?)?.toInt() ?? 0;
    final creatorsCount = (overview['creatorsCount'] as num?)?.toInt() ?? 0;
    final podcastsCount = (overview['podcastsCount'] as num?)?.toInt() ?? 0;
    final unclaimedCount =
        (overview['unclaimedPodcastsCount'] as num?)?.toInt() ?? 0;
    final episodesCount = (overview['episodesCount'] as num?)?.toInt() ?? 0;
    final episodesWeek = (kpis['episodesThisWeek'] as num?)?.toInt() ?? 0;
    final activeListeners24h =
        (kpis['activeListeners24h'] as num?)?.toInt() ?? 0;
    final plays7d = (kpis['plays7d'] as num?)?.toInt() ?? 0;
    final openReports = (overview['openReportsCount'] as num?)?.toInt() ??
        (kpis['openReports'] as num?)?.toInt() ??
        0;
    final pendingClaims = (overview['pendingClaimsCount'] as num?)?.toInt() ?? 0;
    final pendingReviews = ((pendingReview['episodes'] as num?)?.toInt() ?? 0) +
        ((pendingReview['podcasts'] as num?)?.toInt() ?? 0);
    final rssErrors = (overview['rssErrorsCount'] as num?)?.toInt() ?? 0;
    final totalPending =
        _pendingStudioCount + pendingReviews + pendingClaims + openReports;

    return RefreshIndicator(
      color: accent,
      backgroundColor: surface,
      onRefresh: () => _loadOverview(access),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.of(context).padding.bottom + 36,
        ),
        children: [
          if (_loadingOverview)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                valueColor: AlwaysStoppedAnimation(accent),
              ),
            ),
          if (_overviewError != null) ...[
            _buildErrorBanner(
              context,
              _overviewError!,
              onRetry: () => _loadOverview(access),
            ),
            const SizedBox(height: 14),
          ],
          if (canDashboard) ...[
            _sectionLabel(context, 'VUE D\'ENSEMBLE'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    context,
                    key: const Key('admin_kpi_users'),
                    icon: IconsaxPlusLinear.people,
                    label: 'Utilisateurs',
                    value: '$usersCount',
                    subtitle: '$creatorsCount créateurs',
                    onTap: _canViewUsers(access)
                        ? () => context.push('/admin/users')
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _kpiCard(
                    context,
                    key: const Key('admin_kpi_podcasts'),
                    icon: IconsaxPlusLinear.microphone_2,
                    label: 'Émissions',
                    value: '$podcastsCount',
                    subtitle: '$unclaimedCount non revend.',
                    onTap: hasAdminPermission(access, 'catalog.view')
                        ? () => _switchTab(_AdminTab.catalog, access)
                        : null,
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
                    key: const Key('admin_kpi_episodes'),
                    icon: IconsaxPlusLinear.music_dashboard,
                    label: 'Épisodes',
                    value: '$episodesCount',
                    subtitle: '+$episodesWeek cette sem.',
                    onTap: hasAdminPermission(access, 'catalog.view')
                        ? () => _switchTab(_AdminTab.catalog, access)
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _kpiCard(
                    context,
                    key: const Key('admin_kpi_pending'),
                    icon: IconsaxPlusLinear.clock,
                    label: 'En attente',
                    value: '$totalPending',
                    subtitle:
                        '$_pendingStudioCount studio · ${pendingReviews + pendingClaims + openReports} modér.',
                    highlight: totalPending > 0,
                    onTap: () {
                      if (_pendingStudioCount > 0 &&
                          hasAdminPermission(access, 'offers.view')) {
                        _switchTab(_AdminTab.studio, access);
                      } else if (_canViewModeration(access)) {
                        _switchTab(_AdminTab.moderation, access);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _miniMetric(
                      context,
                      label: 'Auditeurs 24h',
                      value: '$activeListeners24h',
                    ),
                  ),
                  Container(width: 1, height: 30, color: border),
                  Expanded(
                    child: _miniMetric(
                      context,
                      label: 'Écoutes 7j',
                      value: '$plays7d',
                    ),
                  ),
                  Container(width: 1, height: 30, color: border),
                  Expanded(
                    child: _miniMetric(
                      context,
                      label: 'Erreurs RSS',
                      value: '$rssErrors',
                      isAlert: rssErrors > 0,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          if (alerts.isNotEmpty) ...[
            _sectionLabel(context, 'ALERTES'),
            const SizedBox(height: 8),
            ...alerts.map((alert) {
              final level = (alert['level'] ?? 'INFO').toString().toUpperCase();
              final isError = level == 'ERROR';
              final color = isError ? BkoTheme.getError(context) : accent;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(
                      isError
                          ? IconsaxPlusLinear.close_circle
                          : IconsaxPlusLinear.info_circle,
                      size: 18,
                      color: color,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        (alert['message'] ?? '').toString(),
                        style: BkoTheme.fontPoppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: textPri,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 14),
          ],
          _sectionLabel(context, 'MODULES'),
          const SizedBox(height: 10),
          if (_canViewUsers(access))
            _moduleShortcutTile(
              context,
              key: const Key('admin_shortcut_users'),
              icon: IconsaxPlusLinear.user_edit,
              title: 'Utilisateurs & Rôles',
              subtitle: 'Créer, modifier, vérifier et gérer les comptes',
              badgeCount: 0,
              onTap: () => context.push('/admin/users'),
            ),
          if (hasAdminPermission(access, 'catalog.view'))
            _moduleShortcutTile(
              context,
              key: const Key('admin_shortcut_catalog'),
              icon: IconsaxPlusLinear.radio,
              title: 'Émissions & Synchronisation',
              subtitle: 'Publier, dépublier et synchroniser RSS / YouTube',
              badgeCount: 0,
              onTap: () => _switchTab(_AdminTab.catalog, access),
            ),
          if (hasAdminPermission(access, 'offers.view'))
            _moduleShortcutTile(
              context,
              key: const Key('admin_shortcut_studio'),
              icon: IconsaxPlusLinear.calendar_tick,
              title: 'Réservations Studio',
              subtitle: 'Confirmer, suivre ou annuler les réservations',
              badgeCount: _pendingStudioCount,
              onTap: () => _switchTab(_AdminTab.studio, access),
            ),
          if (_canViewModeration(access))
            _moduleShortcutTile(
              context,
              key: const Key('admin_shortcut_moderation'),
              icon: IconsaxPlusLinear.shield_security,
              title: 'Demandes & Modération',
              subtitle: 'Validations, revendications, signalements et idées',
              badgeCount: pendingReviews + pendingClaims + openReports,
              onTap: () => _switchTab(_AdminTab.moderation, access),
            ),
          if (!canDashboard &&
              !_canViewUsers(access) &&
              !hasAdminPermission(access, 'catalog.view') &&
              !hasAdminPermission(access, 'offers.view') &&
              !_canViewModeration(access))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Aucun module actif pour vos droits actuels.',
                style: BkoTheme.fontPoppins(fontSize: 13, color: textSec),
              ),
            ),
        ],
      ),
    );
  }

  // ═══════════════════════════ TAB 2 : ÉMISSIONS ═══════════════════════════

  Widget _buildCatalogTab(BuildContext context, Map<String, dynamic> access) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final canEdit = !_catalogOffline && hasAdminPermission(access, 'catalog.edit');
    final pairs = <(Map<String, dynamic>, Map<String, dynamic>, String)>[];
    for (var i = 0; i < _podcasts.length; i++) {
      final a = _podcasts[i];
      final name = decodeHtmlEntities(a['name']).trim().toLowerCase();
      if (name.isEmpty) continue;
      for (final b in _podcasts.skip(i + 1)) {
        if (name != decodeHtmlEntities(b['name']).trim().toLowerCase()) continue;
        final ids = ['${a['id']}', '${b['id']}']..sort();
        final key = ids.join('/');
        if (!_ignoredPairs.contains(key)) pairs.add((a,b,key));
      }
    }

    const filters = [
      ('', 'Tous'),
      ('PUBLISHED', 'Publié'),
      ('DRAFT', 'Brouillon'),
      ('PENDING_REVIEW', 'En attente'),
      ('ARCHIVED', 'Archivé'),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _catalogSearchCtrl,
            onChanged: (_) {
              _catalogDebounce?.cancel();
              _catalogDebounce = Timer(
                const Duration(milliseconds: 350),
                () => _loadCatalog(access),
              );
            },
            style: BkoTheme.fontPoppins(fontSize: 13.5, color: textPri),
            decoration: InputDecoration(
              hintText: 'Rechercher une émission...',
              hintStyle: BkoTheme.fontPoppins(fontSize: 13, color: textSec),
              prefixIcon: Icon(
                IconsaxPlusLinear.search_normal_1,
                size: 18,
                color: textSec,
              ),
              filled: true,
              fillColor: surface,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: accent),
              ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final source in const [('', 'Toutes les sources'), ('rss','RSS seul'), ('youtube','YouTube seul'), ('both','RSS + YouTube'), ('manual','Upload')])
              Padding(padding: const EdgeInsets.only(right: 8), child: FilterChip(
                label: Text(source.$2), selected: _catalogSource == source.$1,
                onSelected: (_) {
                  setState(() => _catalogSource = source.$1);
                  _loadCatalog(access);
                },
              )),
          ]),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final (value, label) = filters[i];
              return _filterChip(
                ctx,
                label: label,
                selected: _catalogStatusFilter == value,
                onTap: () {
                  setState(() => _catalogStatusFilter = value);
                  _loadCatalog(access);
                },
              );
            },
          ),
        ),
        if (_catalogOffline && !_loadingCatalog) TextButton.icon(
          onPressed: () => _loadCatalog(access), icon: const Icon(IconsaxPlusLinear.refresh),
          label: const Text('Hors ligne · Actualiser')),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingCatalog
              ? ListView.builder(itemCount: 4, itemBuilder: (_, __) => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: BkoSkeletonBox(height: 112)))
              : _catalogError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: _buildErrorBanner(
                          context,
                          _catalogError!,
                          onRetry: () => _loadCatalog(access),
                        ),
                      ),
                    )
                  : _podcasts.isEmpty
                      ? _emptyBox(
                          context,
                          icon: IconsaxPlusLinear.microphone_2,
                          title: 'Aucune émission trouvée',
                          subtitle:
                              'Ajustez la recherche ou le filtre de statut.',
                        )
                      : RefreshIndicator(
                          color: accent,
                          backgroundColor: surface,
                          onRefresh: () => _loadCatalog(access),
                          child: ListView.separated(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              4,
                              16,
                              MediaQuery.of(context).padding.bottom + 36,
                            ),
                            itemCount: _podcasts.length + (pairs.isEmpty ? 0 : 1),
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (ctx, i) {
                              if (i == 0 && pairs.isNotEmpty) {
                                return ExpansionTile(title: const Text('Fusions suggérées'),
                                  subtitle: Text('${pairs.length} doublon(s) possible(s) sur cette page'),
                                  children: [for (final pair in pairs) ListTile(
                                    title: Text('${pair.$1['slug']} · ${pair.$2['slug']}'),
                                    subtitle: const Text('Noms identiques à 100 %'),
                                    trailing: TextButton(onPressed: () => setState(() => _ignoredPairs.add(pair.$3)), child: const Text('Ignorer')),
                                  )]);
                              }
                              return _buildPodcastCard(ctx, access, _podcasts[i - (pairs.isEmpty ? 0 : 1)], canEdit: canEdit);
                            },
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _syncState(BuildContext context, String source, Map info) {
    final status = info['status'] ?? info['syncStatus'];
    final last = DateTime.tryParse('${info['lastSuccessfulSyncAt'] ?? info['lastSyncAt'] ?? ''}');
    final age = last == null ? null : DateTime.now().difference(last);
    final ago = age == null ? '' : age.inDays > 0 ? 'il y a ${age.inDays} j' : age.inHours > 0 ? 'il y a ${age.inHours} h' : age.inMinutes > 0 ? 'il y a ${age.inMinutes} min' : 'à l’instant';
    final label = switch (status) {
      'ERROR' => 'Erreur',
      'SYNCING' => 'Synchro…',
      _ when info['syncEnabled'] == false || status == 'PAUSED' => 'En pause',
      _ => last == null ? 'En attente' : 'À jour · $ago',
    };
    final color = label.startsWith('À jour') ? BkoTheme.getSuccess(context) : status == 'ERROR' ? BkoTheme.getError(context) : status == 'SYNCING' ? BkoTheme.getAccent(context) : BkoTheme.getTextSecondary(context);
    final caption = '$source · $label';
    if (status == 'ERROR') {
      return TextButton.icon(icon: Icon(IconsaxPlusLinear.warning_2, color: color), label: Text(caption), onPressed: () {
        BkoToast.showError(context, title: caption, message: '${info['error'] ?? info['errorMessage'] ?? 'Réessayez la synchronisation.'}');
      });
    }
    return Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8), Flexible(child: Text(caption)),
    ]));
  }

  Widget _buildPodcastCard(
    BuildContext context,
    Map<String, dynamic> access,
    Map<String, dynamic> podcast, {
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    final id = podcast['id']?.toString() ?? '';
    final slug = podcast['slug']?.toString() ?? '';
    final name = decodeHtmlEntities(podcast['name'], fallback: 'Émission');
    final status = (podcast['status'] ?? 'DRAFT').toString().toUpperCase();
    final cover = BkoApi.sanitizeMediaUrl(podcast['cover']) ?? '';
    final episodesCount = (podcast['_count'] is Map
            ? (podcast['_count']['episodes'] as num?)?.toInt()
            : null) ??
        0;
    final hasRss = podcast['hasRss'] == true || podcast['rssFeed'] is Map;
    final hasYoutube = podcast['hasYoutube'] == true || podcast['youtubeChannel'] is Map || _youtubePodcastIds.contains(id);

    final sync = podcast['sync'] is Map ? podcast['sync'] as Map : const {};
    final rss = sync['rss'] ?? podcast['rssFeed'];
    final youtube = sync['youtube'] ?? podcast['youtubeChannel'];
    final clips = podcast['clipsCount'] ?? podcast['_count']?['clips'];
    final isPublished = status == 'PUBLISHED';
    final isArchived = status == 'ARCHIVED';
    final statusBusy = _busyKeys.contains('podcast-status:$id');
    final rssBusy = _busyKeys.contains('podcast-rss:$id');
    final ytBusy = _busyKeys.contains('podcast-yt:$id');

    return Container(
      key: Key('admin_podcast_card_$id'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: slug.isNotEmpty
                ? () {
                    BkoHaptics.light();
                    context.push('/podcasts/${Uri.encodeComponent(slug)}');
                  }
                : null,
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: cover.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: cover,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => ColoredBox(
                              color: surfaceElevated,
                              child: Icon(
                                IconsaxPlusLinear.microphone_2,
                                size: 20,
                                color: accent,
                              ),
                            ),
                          )
                        : ColoredBox(
                            color: surfaceElevated,
                            child: Icon(
                              IconsaxPlusLinear.microphone_2,
                              size: 20,
                              color: accent,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontPoppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textPri,
                        ),
                      ),
                      if (slug.isNotEmpty) Text(slug, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: textSec)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _statusBadge(
                            context,
                            _podcastStatusLabel(status),
                            _podcastStatusColor(context, status),
                          ),
                          Text(
                            '$episodesCount ép.',
                            style: BkoTheme.fontPoppins(
                              fontSize: 11.5,
                              color: textSec,
                            ),
                          ),
                          if (clips is num) Text('$clips clip${clips == 1 ? '' : 's'}', style: TextStyle(color: textSec)),
                          if (!hasRss && !hasYoutube) _statusBadge(context, 'Upload', accent, icon: IconsaxPlusLinear.document_upload),
                          if (hasRss)
                            _statusBadge(context, 'RSS', accent, icon: IconsaxPlusLinear.radio),
                          if (hasYoutube)
                            _statusBadge(context, 'YouTube', accent, icon: IconsaxPlusLinear.video_play),
                        ],
                      ),
                    ],
                  ),
                ),
                if (canEdit)
                  PopupMenuButton<String>(
                    tooltip: 'Actions pour $name',
                    icon: const Icon(IconsaxPlusLinear.more),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Modifier')),
                      if (youtube is Map && youtube['syncEnabled'] is bool)
                        PopupMenuItem(value: 'pause', child: Text(youtube['syncEnabled'] == true ? 'Pause YouTube' : 'Reprendre YouTube')),
                    ],
                    onSelected: (action) async {
                      final token = ref.read(authProvider).token;
                      if (action == 'edit') {
                        final value = await _promptNoteDialog(title: 'Modifier le nom', hint: 'Nom de l’émission', confirmLabel: 'Enregistrer', required: true, initialValue: name);
                        if (!mounted || value == null || value == name) return;
                        await _runBusyAction('edit:$id', () async {
                          await BkoApi.patch('/admin/podcasts/$id', {'name': value}, token: token);
                          if (mounted) await _loadCatalog(access);
                        });
                      } else if (action == 'pause' && youtube is Map) {
                        await _runBusyAction('pause:$id', () async {
                          await BkoApi.patch('/admin/podcasts/$id/youtube/settings', {'syncEnabled': youtube['syncEnabled'] != true}, token: token);
                          if (mounted) await _loadCatalog(access);
                        });
                      }
                    },
                  )
                else if (slug.isNotEmpty)
                  Icon(
                    IconsaxPlusLinear.arrow_right_3,
                    size: 16,
                    color: textSec,
                  ),
              ],
            ),
          ),
          if (rss is Map && (rss['status'] ?? rss['syncStatus']) != null)
            _syncState(context, 'RSS', rss),
          if (youtube is Map && (youtube['status'] ?? youtube['syncStatus']) != null)
            _syncState(context, 'YouTube', youtube),
          if (canEdit) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: border),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  key: Key('admin_podcast_toggle_$id'),
                  icon: isPublished
                      ? IconsaxPlusLinear.eye_slash
                      : IconsaxPlusLinear.eye,
                  label: isPublished ? 'Dépublier' : 'Publier',
                  busy: statusBusy,
                  accentColor: isPublished
                      ? textSec
                      : BkoTheme.getSuccess(context),
                  onTap: () => _updatePodcastStatus(
                    access,
                    podcast,
                    isPublished ? 'DRAFT' : 'PUBLISHED',
                  ),
                ),
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.archive_add,
                  label: isArchived ? 'Restaurer' : 'Archiver',
                  busy: statusBusy,
                  accentColor: textSec,
                  onTap: () => _updatePodcastStatus(
                    access,
                    podcast,
                    isArchived ? 'DRAFT' : 'ARCHIVED',
                  ),
                ),
                if (hasRss)
                  _actionChip(
                    context,
                    key: Key('admin_podcast_rss_$id'),
                    icon: IconsaxPlusLinear.refresh,
                    label: 'Synchro RSS',
                    busy: rssBusy || (rss is Map && (rss['status'] ?? rss['syncStatus']) == 'SYNCING'),
                    accentColor: accent,
                    onTap: () => _syncPodcastRss(podcast),
                  ),
                if (hasYoutube)
                  _actionChip(
                    context,
                    key: Key('admin_podcast_yt_$id'),
                    icon: IconsaxPlusLinear.video_play,
                    label: 'Synchro YT',
                    busy: ytBusy || (youtube is Map && (youtube['status'] ?? youtube['syncStatus']) == 'SYNCING'),
                    accentColor: accent,
                    onTap: () => _syncPodcastYoutube(podcast),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════ TAB 3 : STUDIO ═══════════════════════════

  Widget _buildStudioTab(BuildContext context, Map<String, dynamic> access) {
    final surface = BkoTheme.getBgSurface(context);
    final accent = BkoTheme.getAccent(context);
    final canEdit = hasAdminPermission(access, 'offers.edit');

    const filters = [
      ('PENDING', 'En attente'),
      ('REVIEWING', 'En étude'),
      ('CONFIRMED', 'Confirmées'),
      ('', 'Toutes'),
    ];

    return Column(
      children: [
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final (value, label) = filters[i];
              return _filterChip(
                ctx,
                label: label,
                selected: _studioStatusFilter == value,
                onTap: () {
                  setState(() => _studioStatusFilter = value);
                  _loadBookings(access);
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingStudio
              ? Center(child: CircularProgressIndicator(color: accent))
              : _studioError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: _buildErrorBanner(
                          context,
                          _studioError!,
                          onRetry: () => _loadBookings(access),
                        ),
                      ),
                    )
                  : _bookings.isEmpty
                      ? _emptyBox(
                          context,
                          icon: IconsaxPlusLinear.calendar_tick,
                          title: 'Aucune réservation',
                          subtitle:
                              'Aucune demande studio dans cette catégorie.',
                        )
                      : RefreshIndicator(
                          color: accent,
                          backgroundColor: surface,
                          onRefresh: () => _loadBookings(access),
                          child: ListView.separated(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              4,
                              16,
                              MediaQuery.of(context).padding.bottom + 36,
                            ),
                            itemCount: _bookings.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (ctx, i) => _buildBookingCard(
                              ctx,
                              access,
                              _bookings[i],
                              canEdit: canEdit,
                            ),
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _buildBookingCard(
    BuildContext context,
    Map<String, dynamic> access,
    Map<String, dynamic> booking, {
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final success = BkoTheme.getSuccess(context);
    final err = BkoTheme.getError(context);

    final id = booking['id']?.toString() ?? '';
    final reference = (booking['reference'] ?? '').toString();
    final status = (booking['status'] ?? 'PENDING').toString().toUpperCase();
    final statusLabel =
        (booking['statusLabel'] ?? _bookingStatusLabel(status)).toString();
    final contactName = (booking['contactName'] ?? 'Client').toString();
    final podcastName = (booking['podcastName'] ?? booking['company'] ?? '')
        .toString()
        .trim();
    final needLabel =
        (booking['needLabel'] ?? booking['needType'] ?? '').toString();
    final spaceLabel =
        (booking['spaceLabel'] ?? booking['studioLocation'] ?? '').toString();
    final date = (booking['preferredDate'] ?? '').toString();
    final slot = (booking['timeSlot'] ?? '').toString();
    final phone = (booking['phone'] ?? '').toString();
    final price = (booking['estimatedPrice'] ?? '').toString();
    final busy = _busyKeys.contains('booking:$id');

    final canConfirm = status == 'PENDING' ||
        status == 'REVIEWING' ||
        status == 'RESCHEDULED';
    final canComplete = status == 'CONFIRMED';

    return Container(
      key: Key('admin_booking_card_$id'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  contactName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: textPri,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _statusBadge(
                context,
                statusLabel,
                _bookingStatusColor(context, status),
              ),
            ],
          ),
          if (reference.isNotEmpty || podcastName.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              [
                if (reference.isNotEmpty) reference,
                if (podcastName.isNotEmpty) podcastName,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(fontSize: 12, color: textSec),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              if (needLabel.isNotEmpty)
                _inlineMeta(context, IconsaxPlusLinear.microphone_2, needLabel),
              if (date.isNotEmpty || slot.isNotEmpty)
                _inlineMeta(
                  context,
                  IconsaxPlusLinear.calendar,
                  [if (date.isNotEmpty) date, if (slot.isNotEmpty) slot]
                      .join(' · '),
                ),
              if (spaceLabel.isNotEmpty)
                _inlineMeta(context, IconsaxPlusLinear.location, spaceLabel),
              if (phone.isNotEmpty)
                _inlineMeta(context, IconsaxPlusLinear.call, phone),
              if (price.isNotEmpty)
                _inlineMeta(context, IconsaxPlusLinear.tag, price),
            ],
          ),
          if (canEdit && (canConfirm || canComplete)) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: border),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canConfirm)
                  _actionChip(
                    context,
                    key: Key('admin_booking_confirm_$id'),
                    icon: IconsaxPlusLinear.tick_circle,
                    label: 'Confirmer',
                    busy: busy,
                    accentColor: success,
                    onTap: () =>
                        _updateBookingStatus(access, booking, 'CONFIRMED'),
                  ),
                if (canComplete)
                  _actionChip(
                    context,
                    icon: IconsaxPlusLinear.tick_circle,
                    label: 'Terminer',
                    busy: busy,
                    accentColor: success,
                    onTap: () =>
                        _updateBookingStatus(access, booking, 'COMPLETED'),
                  ),
                _actionChip(
                  context,
                  key: Key('admin_booking_cancel_$id'),
                  icon: IconsaxPlusLinear.close_circle,
                  label: canConfirm ? 'Refuser' : 'Annuler',
                  busy: busy,
                  accentColor: err,
                  onTap: () => _updateBookingStatus(
                    access,
                    booking,
                    'CANCELLED',
                    askReason: true,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════ TAB 4 : MODÉRATION ═══════════════════════════

  Widget _buildModerationTab(
      BuildContext context, Map<String, dynamic> access) {
    final surface = BkoTheme.getBgSurface(context);
    final accent = BkoTheme.getAccent(context);
    final sections = _availableModerationSections(access);
    if (sections.isEmpty) {
      return _emptyBox(
        context,
        icon: IconsaxPlusLinear.shield_security,
        title: 'Aucun droit de modération',
        subtitle: 'Vous n\'avez pas accès à ces files d\'attente.',
      );
    }
    if (!sections.contains(_moderationSection)) {
      _moderationSection = sections.first;
    }

    return Column(
      children: [
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: sections.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final s = sections[i];
              final count = switch (s) {
                _ModerationSection.reviews =>
                  _pendingReviewPodcasts.length + _pendingReviewEpisodes.length,
                _ModerationSection.claims => _pendingClaims.length,
                _ModerationSection.reports => _openReports.length,
                _ModerationSection.suggestions => _pendingSuggestions.length,
              };
              final label = switch (s) {
                _ModerationSection.reviews => 'Validations',
                _ModerationSection.claims => 'Revendications',
                _ModerationSection.reports => 'Signalements',
                _ModerationSection.suggestions => 'Propositions',
              };
              return _filterChip(
                ctx,
                label: count > 0 ? '$label ($count)' : label,
                selected: _moderationSection == s,
                onTap: () => setState(() => _moderationSection = s),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingModeration
              ? Center(child: CircularProgressIndicator(color: accent))
              : _moderationError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: _buildErrorBanner(
                          context,
                          _moderationError!,
                          onRetry: () => _loadModeration(access),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      color: accent,
                      backgroundColor: surface,
                      onRefresh: () => _loadModeration(access),
                      child: _buildModerationList(context, access),
                    ),
        ),
      ],
    );
  }

  Widget _buildModerationList(
      BuildContext context, Map<String, dynamic> access) {
    final bottomPad = MediaQuery.of(context).padding.bottom + 36;
    switch (_moderationSection) {
      case _ModerationSection.reviews:
        final items = <(bool isPodcast, Map<String, dynamic> item)>[
          ..._pendingReviewPodcasts.map((p) => (true, p)),
          ..._pendingReviewEpisodes.map((e) => (false, e)),
        ];
        if (items.isEmpty) {
          return _emptyScrollable(
            context,
            icon: IconsaxPlusLinear.tick_circle,
            title: 'File de validation vide',
            subtitle: 'Aucune émission ni épisode en attente de validation.',
          );
        }
        final canEdit = hasAdminPermission(access, 'reviews.edit');
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (ctx, i) {
            final (isPodcast, item) = items[i];
            return _buildReviewCard(
              ctx,
              access,
              isPodcast: isPodcast,
              item: item,
              canEdit: canEdit,
            );
          },
        );

      case _ModerationSection.claims:
        if (_pendingClaims.isEmpty) {
          return _emptyScrollable(
            context,
            icon: IconsaxPlusLinear.verify,
            title: 'Aucune revendication en attente',
            subtitle: 'Toutes les demandes créateurs ont été traitées.',
          );
        }
        final canEdit = hasAdminPermission(access, 'claims.edit');
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
          itemCount: _pendingClaims.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (ctx, i) => _buildClaimCard(
            ctx,
            access,
            _pendingClaims[i],
            canEdit: canEdit,
          ),
        );

      case _ModerationSection.reports:
        if (_openReports.isEmpty) {
          return _emptyScrollable(
            context,
            icon: IconsaxPlusLinear.flag,
            title: 'Aucun signalement ouvert',
            subtitle: 'La file de modération est propre.',
          );
        }
        final canEdit = hasAdminPermission(access, 'moderation.edit');
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
          itemCount: _openReports.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (ctx, i) => _buildReportCard(
            ctx,
            access,
            _openReports[i],
            canEdit: canEdit,
          ),
        );

      case _ModerationSection.suggestions:
        if (_pendingSuggestions.isEmpty) {
          return _emptyScrollable(
            context,
            icon: IconsaxPlusLinear.radio,
            title: 'Aucune proposition en attente',
            subtitle: 'Les suggestions d\'émissions apparaîtront ici.',
          );
        }
        final canEdit = hasAdminPermission(access, 'catalog.edit');
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
          itemCount: _pendingSuggestions.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (ctx, i) => _buildSuggestionCard(
            ctx,
            access,
            _pendingSuggestions[i],
            canEdit: canEdit,
          ),
        );
    }
  }

  Widget _buildReviewCard(
    BuildContext context,
    Map<String, dynamic> access, {
    required bool isPodcast,
    required Map<String, dynamic> item,
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final id = item['id']?.toString() ?? '';
    final title = decodeHtmlEntities(
      isPodcast ? item['name'] : item['title'],
      fallback: isPodcast ? 'Émission' : 'Épisode',
    );
    final sub = isPodcast
        ? ((item['members'] is List && (item['members'] as List).isNotEmpty)
            ? ((item['members'][0]?['user']?['fullName'] ??
                    item['members'][0]?['user']?['email'] ??
                    '')
                .toString())
            : '')
        : decodeHtmlEntities(item['podcast']?['name'] ?? '');
    final busy = _busyKeys.contains('review:$id');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _statusBadge(
                context,
                isPodcast ? 'Émission' : 'Épisode',
                accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textPri,
                  ),
                ),
              ),
            ],
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(fontSize: 12, color: textSec),
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.tick_circle,
                  label: 'Valider',
                  busy: busy,
                  accentColor: BkoTheme.getSuccess(context),
                  onTap: () => _reviewItem(
                    access,
                    isPodcast: isPodcast,
                    item: item,
                    decision: 'APPROVE',
                  ),
                ),
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.close_circle,
                  label: 'Refuser',
                  busy: busy,
                  accentColor: BkoTheme.getError(context),
                  onTap: () => _reviewItem(
                    access,
                    isPodcast: isPodcast,
                    item: item,
                    decision: 'REJECT',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildClaimCard(
    BuildContext context,
    Map<String, dynamic> access,
    Map<String, dynamic> claim, {
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final id = claim['id']?.toString() ?? '';
    final podcastName =
        decodeHtmlEntities(claim['podcast']?['name'], fallback: 'Émission');
    final userName =
        (claim['user']?['fullName'] ?? claim['user']?['email'] ?? 'Créateur')
            .toString();
    final proof = (claim['proofDescription'] ?? '').toString().trim();
    final busy = _busyKeys.contains('claim:$id');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            podcastName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: BkoTheme.fontPoppins(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPri,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Demandeur : $userName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: BkoTheme.fontPoppins(fontSize: 12, color: textSec),
          ),
          if (proof.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              proof,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 12.5,
                color: textPri,
                height: 1.35,
              ),
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.tick_circle,
                  label: 'Valider',
                  busy: busy,
                  accentColor: BkoTheme.getSuccess(context),
                  onTap: () => _reviewClaim(access, claim, 'APPROVED'),
                ),
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.close_circle,
                  label: 'Refuser',
                  busy: busy,
                  accentColor: BkoTheme.getError(context),
                  onTap: () => _reviewClaim(access, claim, 'REJECTED'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReportCard(
    BuildContext context,
    Map<String, dynamic> access,
    Map<String, dynamic> report, {
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final err = BkoTheme.getError(context);
    final id = report['id']?.toString() ?? '';
    final targetType = (report['targetType'] ?? '').toString().toUpperCase();
    final target = report['target'] is Map ? report['target'] as Map : null;
    final targetLabel =
        decodeHtmlEntities(target?['label'], fallback: targetType);
    final reason = (report['reason'] ?? 'OTHER').toString();
    final description = (report['description'] ?? '').toString().trim();
    final reporter = (report['reporter']?['fullName'] ?? '').toString();
    final canSuspend = targetType == 'PODCAST' || targetType == 'EPISODE';
    final busy = _busyKeys.contains('report:$id');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _statusBadge(context, reason, err),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  targetLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BkoTheme.fontPoppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: textPri,
                  ),
                ),
              ),
            ],
          ),
          if (reporter.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Signalé par $reporter',
              style: BkoTheme.fontPoppins(fontSize: 11.5, color: textSec),
            ),
          ],
          if (description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 12.5,
                color: textPri,
                height: 1.35,
              ),
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.tick_circle,
                  label: 'Résoudre',
                  busy: busy,
                  accentColor: BkoTheme.getSuccess(context),
                  onTap: () => _handleReport(
                    access,
                    report,
                    status: 'RESOLVED',
                  ),
                ),
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.close_circle,
                  label: 'Classer',
                  busy: busy,
                  accentColor: textSec,
                  onTap: () => _handleReport(
                    access,
                    report,
                    status: 'DISMISSED',
                  ),
                ),
                if (canSuspend)
                  _actionChip(
                    context,
                    icon: IconsaxPlusLinear.flag,
                    label: 'Retirer',
                    busy: busy,
                    accentColor: err,
                    onTap: () => _handleReport(
                      access,
                      report,
                      status: 'RESOLVED',
                      action: 'SUSPEND_TARGET',
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSuggestionCard(
    BuildContext context,
    Map<String, dynamic> access,
    Map<String, dynamic> suggestion, {
    required bool canEdit,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final id = suggestion['id']?.toString() ?? '';
    final name = decodeHtmlEntities(suggestion['name'], fallback: 'Proposition');
    final details = (suggestion['details'] ?? '').toString().trim();
    final sourceUrl = (suggestion['sourceUrl'] ?? '').toString().trim();
    final busy = _busyKeys.contains('suggestion:$id');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: BkoTheme.fontPoppins(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: textPri,
            ),
          ),
          if (sourceUrl.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              sourceUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 11.5,
                color: BkoTheme.getAccent(context),
              ),
            ),
          ],
          if (details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              details,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(fontSize: 12.5, color: textSec),
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.tick_circle,
                  label: 'Approuver',
                  busy: busy,
                  accentColor: BkoTheme.getSuccess(context),
                  onTap: () => _updateSuggestion(access, suggestion, 'APPROVED'),
                ),
                _actionChip(
                  context,
                  icon: IconsaxPlusLinear.close_circle,
                  label: 'Refuser',
                  busy: busy,
                  accentColor: BkoTheme.getError(context),
                  onTap: () => _updateSuggestion(access, suggestion, 'REJECTED'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════ HELPERS UI ═══════════════════════════

  int _totalModerationPending() {
    if (_moderationLoaded) {
      return _pendingReviewPodcasts.length +
          _pendingReviewEpisodes.length +
          _pendingClaims.length +
          _openReports.length +
          _pendingSuggestions.length;
    }
    final overview = _dashboardMetrics['overview'] is Map
        ? _dashboardMetrics['overview'] as Map
        : const {};
    final pendingReview = _overviewData['pendingReview'] is Map
        ? _overviewData['pendingReview'] as Map
        : const {};
    return ((overview['pendingClaimsCount'] as num?)?.toInt() ?? 0) +
        ((overview['openReportsCount'] as num?)?.toInt() ?? 0) +
        ((pendingReview['episodes'] as num?)?.toInt() ?? 0) +
        ((pendingReview['podcasts'] as num?)?.toInt() ?? 0);
  }

  IconData _tabIcon(_AdminTab tab) {
    switch (tab) {
      case _AdminTab.overview:
        return IconsaxPlusLinear.chart_2;
      case _AdminTab.catalog:
        return IconsaxPlusLinear.microphone_2;
      case _AdminTab.studio:
        return IconsaxPlusLinear.calendar_tick;
      case _AdminTab.moderation:
        return IconsaxPlusLinear.shield_security;
    }
  }

  String _tabLabel(_AdminTab tab) {
    switch (tab) {
      case _AdminTab.overview:
        return 'Aperçu';
      case _AdminTab.catalog:
        return 'Émissions';
      case _AdminTab.studio:
        return 'Studio';
      case _AdminTab.moderation:
        return 'Demandes';
    }
  }

  String _podcastStatusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'PUBLISHED':
        return 'Publié';
      case 'DRAFT':
        return 'Brouillon';
      case 'PENDING_REVIEW':
        return 'En attente';
      case 'ARCHIVED':
        return 'Archivé';
      case 'SUSPENDED':
        return 'Suspendu';
      case 'UNLISTED':
        return 'Non listé';
      default:
        return status;
    }
  }

  Color _podcastStatusColor(BuildContext context, String status) {
    switch (status.toUpperCase()) {
      case 'PUBLISHED':
        return BkoTheme.getSuccess(context);
      case 'PENDING_REVIEW':
        return BkoTheme.getAccent(context);
      case 'SUSPENDED':
        return BkoTheme.getError(context);
      default:
        return BkoTheme.getTextSecondary(context);
    }
  }

  String _bookingStatusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'PENDING':
        return 'En attente';
      case 'REVIEWING':
        return 'En étude';
      case 'CONFIRMED':
        return 'Confirmée';
      case 'RESCHEDULED':
        return 'Reprogrammée';
      case 'CANCELLED':
        return 'Annulée';
      case 'COMPLETED':
        return 'Terminée';
      default:
        return status;
    }
  }

  Color _bookingStatusColor(BuildContext context, String status) {
    switch (status.toUpperCase()) {
      case 'CONFIRMED':
      case 'COMPLETED':
        return BkoTheme.getSuccess(context);
      case 'PENDING':
      case 'REVIEWING':
      case 'RESCHEDULED':
        return BkoTheme.getAccent(context);
      case 'CANCELLED':
        return BkoTheme.getError(context);
      default:
        return BkoTheme.getTextSecondary(context);
    }
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Text(
      text,
      style: BkoTheme.fontPoppins(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: BkoTheme.getTextMuted(context),
      ),
    );
  }

  Widget _kpiCard(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    required String value,
    required String subtitle,
    bool highlight = false,
    VoidCallback? onTap,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return BkoBounceable(
      onTap: onTap == null
          ? null
          : () {
              BkoHaptics.light();
              onTap();
            },
      child: Container(
        key: key,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlight ? accent.withValues(alpha: 0.45) : border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BkoTheme.fontPoppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSec,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: BkoTheme.fontPoppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: textPri,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BkoTheme.fontPoppins(
                fontSize: 11,
                color: textSec,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniMetric(
    BuildContext context, {
    required String label,
    required String value,
    bool isAlert = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: BkoTheme.fontPoppins(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: isAlert
                    ? BkoTheme.getError(context)
                    : BkoTheme.getTextPrimary(context),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: BkoTheme.fontPoppins(
              fontSize: 10.5,
              color: BkoTheme.getTextSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _moduleShortcutTile(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required int badgeCount,
    required VoidCallback onTap,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: BkoBounceable(
        onTap: () {
          BkoHaptics.light();
          onTap();
        },
        child: Container(
          key: key,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: border),
                ),
                child: Center(
                  child: Icon(icon, size: 20, color: accent),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontPoppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: textPri,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontPoppins(
                        fontSize: 11.5,
                        color: textSec,
                      ),
                    ),
                  ],
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: BkoTheme.fontPoppins(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(IconsaxPlusLinear.arrow_right_3, size: 16, color: textSec),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final activeBg = BkoTheme.getActivePillBg(context);
    final activeText = BkoTheme.getActivePillText(context);
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return BkoBounceable(
      onTap: () {
        BkoHaptics.selection();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? activeBg : surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? activeBg : border),
        ),
        child: Text(
          label,
          style: BkoTheme.fontPoppins(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? activeText : textSec,
          ),
        ),
      ),
    );
  }

  Widget _statusBadge(BuildContext context, String label, Color color, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, color: color, size: 12), const SizedBox(width: 4)],
        Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: BkoTheme.fontPoppins(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),]),
    );
  }

  Widget _actionChip(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    required bool busy,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    return BkoBounceable(
      onTap: busy
          ? null
          : () {
              BkoHaptics.light();
              onTap();
            },
      child: Container(
        key: key,
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accentColor.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: accentColor,
                ),
              )
            else
              Icon(icon, size: 14, color: accentColor),
            const SizedBox(width: 6),
            Text(
              label,
              style: BkoTheme.fontPoppins(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: accentColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inlineMeta(BuildContext context, IconData icon, String text) {
    final textSec = BkoTheme.getTextSecondary(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: textSec),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: BkoTheme.fontPoppins(fontSize: 12, color: textSec),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(
    BuildContext context,
    String message, {
    required VoidCallback onRetry,
  }) {
    final surface = BkoTheme.getBgSurface(context);
    final err = BkoTheme.getError(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: err.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(IconsaxPlusLinear.info_circle, size: 18, color: err),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: BkoTheme.fontPoppins(fontSize: 12.5, color: err),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: Text(
              'Réessayer',
              style: BkoTheme.fontPoppins(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: BkoTheme.getAccent(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyBox(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: accent),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: BkoTheme.fontPoppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: textPri,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: BkoTheme.fontPoppins(fontSize: 12.5, color: textSec),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyScrollable(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      children: [
        _emptyBox(context, icon: icon, title: title, subtitle: subtitle),
      ],
    );
  }
}
