import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';
import '../shell/shell_providers.dart';
import 'smart_download_provider.dart';
import 'widgets/download_limit_modal.dart';

export 'smart_download_provider.dart';

/// Exception levée lorsqu'un utilisateur non connecté tente de télécharger plus d'un épisode.
class DownloadLimitException implements Exception {
  final String message;
  const DownloadLimitException(this.message);

  @override
  String toString() => message;
}

enum DownloadStatus {
  pending,
  downloading,
  completed,
  error,
  unsupported,
}

class DownloadTask {
  final String episodeId;
  final String podcastId;
  final String podcastSlug;
  final String episodeSlug;
  final String title;
  final String podcastName;
  final String coverUrl;
  final String audioUrl;
  final DownloadStatus status;
  final double progress; // 0.0 to 1.0
  final String? localPath;
  final int? fileSize;
  final String? errorMessage;
  final DateTime createdAt;

  const DownloadTask({
    required this.episodeId,
    this.podcastId = '',
    required this.podcastSlug,
    required this.episodeSlug,
    required this.title,
    required this.podcastName,
    required this.coverUrl,
    required this.audioUrl,
    required this.status,
    this.progress = 0.0,
    this.localPath,
    this.fileSize,
    this.errorMessage,
    required this.createdAt,
  });

  String get formattedSize {
    if (fileSize == null || fileSize == 0) return '';
    final mb = fileSize! / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} Mo';
  }

  DownloadTask copyWith({
    DownloadStatus? status,
    double? progress,
    String? localPath,
    int? fileSize,
    String? errorMessage,
  }) {
    return DownloadTask(
      episodeId: episodeId,
      podcastId: podcastId,
      podcastSlug: podcastSlug,
      episodeSlug: episodeSlug,
      title: title,
      podcastName: podcastName,
      coverUrl: coverUrl,
      audioUrl: audioUrl,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      localPath: localPath ?? this.localPath,
      fileSize: fileSize ?? this.fileSize,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'episodeId': episodeId,
        'podcastId': podcastId,
        'podcastSlug': podcastSlug,
        'episodeSlug': episodeSlug,
        'title': title,
        'podcastName': podcastName,
        'coverUrl': coverUrl,
        'audioUrl': audioUrl,
        'status': status.name,
        'progress': progress,
        'localPath': localPath,
        'fileSize': fileSize,
        'errorMessage': errorMessage,
        'createdAt': createdAt.toIso8601String(),
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    return DownloadTask(
      episodeId: json['episodeId'] ?? '',
      podcastId: json['podcastId'] ?? '',
      podcastSlug: json['podcastSlug'] ?? '',
      episodeSlug: json['episodeSlug'] ?? '',
      title: json['title'] ?? '',
      podcastName: json['podcastName'] ?? '',
      coverUrl: json['coverUrl'] ?? '',
      audioUrl: json['audioUrl'] ?? '',
      status: DownloadStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => DownloadStatus.error,
      ),
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      localPath: json['localPath'],
      fileSize: json['fileSize'] as int?,
      errorMessage: json['errorMessage'],
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

typedef DownloadApiGet = Future<dynamic> Function(
  String path, {
  String? token,
  bool bypassCache,
});

typedef DownloadApiPost = Future<dynamic> Function(
  String path,
  Map<String, dynamic> body, {
  String? token,
});

typedef DownloadApiPatch = Future<dynamic> Function(
  String path,
  Map<String, dynamic> body, {
  String? token,
});

typedef DownloadExecutor = Future<DownloadTask> Function(DownloadTask task);

class DownloadNotifier extends StateNotifier<List<DownloadTask>> {
  static const _storageKey = 'bko_download_tasks_v1';

  final Ref? _ref;
  final Map<String, CancelToken> _cancelTokens = {};
  final Dio _dio = Dio();
  final DownloadApiGet _apiGet;
  final DownloadApiPost _apiPost;
  final DownloadApiPatch _apiPatch;
  final String? Function()? _tokenReader;
  final bool Function()? _isAuthenticatedReader;
  final SmartDownloadSettings Function()? _smartSettingsReader;
  final Future<bool> Function() _isOnWifi;
  final DownloadExecutor? _customExecutor;

  SmartDownloadSettings _fallbackSmartSettings = const SmartDownloadSettings();
  bool _isSyncingRemote = false;
  bool _isRunningSmartDownloads = false;

  DownloadNotifier([
    this._ref,
    super.state = const [],
  ])  : _apiGet = BkoApi.get,
        _apiPost = BkoApi.post,
        _apiPatch = BkoApi.patch,
        _tokenReader = null,
        _isAuthenticatedReader = null,
        _smartSettingsReader = null,
        _isOnWifi = defaultCheckIsOnWifi,
        _customExecutor = null {
    _loadPersistedTasks();
  }

  /// Constructeur injectable pour les tests unitaires.
  @visibleForTesting
  DownloadNotifier.forTest({
    List<DownloadTask> initialTasks = const [],
    DownloadApiGet? apiGet,
    DownloadApiPost? apiPost,
    DownloadApiPatch? apiPatch,
    String? Function()? tokenReader,
    bool Function()? isAuthenticatedReader,
    SmartDownloadSettings Function()? smartSettingsReader,
    Future<bool> Function()? isOnWifi,
    DownloadExecutor? downloadExecutor,
  })  : _ref = null,
        _apiGet = apiGet ?? BkoApi.get,
        _apiPost = apiPost ?? BkoApi.post,
        _apiPatch = apiPatch ?? BkoApi.patch,
        _tokenReader = tokenReader,
        _isAuthenticatedReader = isAuthenticatedReader,
        _smartSettingsReader = smartSettingsReader,
        _isOnWifi = isOnWifi ?? (() async => true),
        _customExecutor = downloadExecutor,
        super(initialTasks);

  SmartDownloadSettings get smartSettings {
    if (_smartSettingsReader != null) return _smartSettingsReader!();
    if (_ref != null && mounted) return _ref!.read(smartDownloadSettingsProvider);
    return _fallbackSmartSettings;
  }

  String? _readToken() {
    if (_tokenReader != null) return _tokenReader!();
    if (!mounted) return null;
    return _ref?.read(authProvider).token;
  }

  bool _isAuthenticated() {
    if (_isAuthenticatedReader != null) return _isAuthenticatedReader!();
    if (!mounted) return false;
    return _ref?.read(authProvider).isAuthenticated ?? false;
  }

  int get totalDownloadedBytes => state
      .where((t) => t.status == DownloadStatus.completed)
      .fold(0, (sum, t) => sum + (t.fileSize ?? 0));

  String get formattedTotalStorage {
    final mb = totalDownloadedBytes / (1024 * 1024);
    if (mb >= 1024) {
      final gb = mb / 1024;
      return '${gb.toStringAsFixed(2)} Go';
    }
    return '${mb.toStringAsFixed(1)} Mo';
  }

  Future<void> updateSmartSettings({
    bool? enabled,
    bool? smartDownloadsEnabled,
    bool? autoDeletePlayed,
    bool? autoDeleteCompleted,
    bool? autoDownloadNext,
    bool? wifiOnly,
    int? episodesPerShow,
  }) async {
    if (_ref != null) {
      await _ref!.read(smartDownloadSettingsProvider.notifier).updateSettings(
            enabled: enabled ?? smartDownloadsEnabled,
            autoDeletePlayed: autoDeletePlayed ?? autoDeleteCompleted,
            autoDownloadNext: autoDownloadNext,
            wifiOnly: wifiOnly,
            episodesPerShow: episodesPerShow,
          );
      return;
    }

    _fallbackSmartSettings = _fallbackSmartSettings.copyWith(
      enabled: enabled ?? smartDownloadsEnabled,
      autoDeletePlayed: autoDeletePlayed ?? autoDeleteCompleted,
      autoDownloadNext: autoDownloadNext,
      wifiOnly: wifiOnly,
      episodesPerShow: episodesPerShow,
    );
  }

  Future<void> _loadPersistedTasks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      final List<dynamic> list = jsonDecode(raw);
      final tasks = list.map((item) => DownloadTask.fromJson(item)).toList();

      // Vérifier l'existence physique des fichiers pour les tâches terminées
      final verifiedTasks = <DownloadTask>[];
      for (final t in tasks) {
        if (t.status == DownloadStatus.completed && t.localPath != null) {
          final file = File(t.localPath!);
          if (await file.exists()) {
            final size = await file.length();
            verifiedTasks.add(t.copyWith(fileSize: size));
          } else {
            verifiedTasks.add(t.copyWith(
              status: DownloadStatus.error,
              errorMessage: 'Fichier local introuvable',
            ));
          }
        } else if (t.status == DownloadStatus.downloading) {
          verifiedTasks.add(t.copyWith(
            status: DownloadStatus.error,
            errorMessage: 'Téléchargement interrompu',
          ));
        } else {
          verifiedTasks.add(t);
        }
      }

      state = verifiedTasks;
    } catch (_) {}
  }

  Future<void> _savePersistedTasks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonEncode(state.map((t) => t.toJson()).toList());
      await prefs.setString(_storageKey, raw);
    } catch (_) {}
  }

  /// Vérifie la règle de limitation pour les utilisateurs invités (max 1 épisode sans compte)
  void _checkDownloadAllowance() {
    if (!_isAuthenticated()) {
      final activeCount = state
          .where((t) =>
              t.status == DownloadStatus.completed ||
              t.status == DownloadStatus.downloading)
          .length;

      if (activeCount >= 1) {
        throw const DownloadLimitException(
          'Limite de téléchargement sans compte atteinte : Vous pouvez télécharger 1 épisode maximum sans compte. Créez un compte gratuit pour des téléchargements illimités !',
        );
      }
    }
  }

  /// Démarre le téléchargement d'un épisode.
  /// Retourne `true` si l'épisode est terminé (ou lancé en arrière-plan quand `awaitCompletion == false`).
  Future<bool> startDownload(
    Map<String, dynamic> episode, {
    bool isSmartTrigger = false,
    bool awaitCompletion = false,
  }) async {
    final episodeId = '${episode['id'] ?? ''}';
    if (episodeId.isEmpty) return false;

    // Vérifier la règle de limitation des invités
    _checkDownloadAllowance();

    // Déjà téléchargé
    final existingIndex = state.indexWhere((t) => t.episodeId == episodeId);
    if (existingIndex >= 0 &&
        state[existingIndex].status == DownloadStatus.completed) {
      return true;
    }

    // Vérification du flux audio direct
    final audioUrl = BkoApi.extractAudioUrl(episode);
    final videoUrl = BkoApi.extractVideoUrl(episode);

    if (audioUrl == null || audioUrl.isEmpty) {
      if (isSmartTrigger) return false;
      final bool isYoutube = videoUrl != null &&
          (videoUrl.contains('youtube.com') || videoUrl.contains('youtu.be'));
      final task = DownloadTask(
        episodeId: episodeId,
        podcastId: '${episode['podcastId'] ?? episode['podcast']?['id'] ?? ''}',
        podcastSlug: '${episode['podcast']?['slug'] ?? ''}',
        episodeSlug: '${episode['slug'] ?? ''}',
        title: episode['title'] ?? 'Épisode',
        podcastName: episode['podcast']?['name'] ?? '',
        coverUrl: episode['cover'] ?? episode['podcast']?['cover'] ?? '',
        audioUrl: '',
        status: DownloadStatus.unsupported,
        errorMessage: isYoutube
            ? 'Ce contenu est hébergé sur YouTube et ne peut être téléchargé hors ligne.'
            : 'Aucun flux audio direct téléchargeable pour cet épisode.',
        createdAt: DateTime.now(),
      );
      state = [task, ...state.where((t) => t.episodeId != episodeId)];
      await _savePersistedTasks();
      return false;
    }

    final task = DownloadTask(
      episodeId: episodeId,
      podcastId: '${episode['podcastId'] ?? episode['podcast']?['id'] ?? ''}',
      podcastSlug: '${episode['podcast']?['slug'] ?? ''}',
      episodeSlug: '${episode['slug'] ?? ''}',
      title: episode['title'] ?? 'Épisode',
      podcastName: episode['podcast']?['name'] ?? '',
      coverUrl: BkoApi.extractCoverUrl(episode) ??
          '${episode['cover'] ?? episode['podcast']?['cover'] ?? ''}',
      audioUrl: audioUrl,
      status: DownloadStatus.downloading,
      progress: 0.0,
      createdAt: DateTime.now(),
    );

    state = [task, ...state.where((t) => t.episodeId != episodeId)];
    await _savePersistedTasks();

    if (awaitCompletion) {
      return _executeDownload(task);
    }

    _executeDownload(task);
    return true;
  }

  Future<bool> _executeDownload(DownloadTask task) async {
    if (_customExecutor != null) {
      try {
        final finished = await _customExecutor!(task);
        _updateTask(task.episodeId, (_) => finished);
        await _savePersistedTasks();
        return finished.status == DownloadStatus.completed;
      } catch (e) {
        _updateTask(
          task.episodeId,
          (t) => t.copyWith(
            status: DownloadStatus.error,
            errorMessage: 'Erreur inattendue : $e',
          ),
        );
        await _savePersistedTasks();
        return false;
      }
    }

    final cancelToken = CancelToken();
    _cancelTokens[task.episodeId] = cancelToken;

    try {
      final dir = await getApplicationDocumentsDirectory();
      final downloadsDir = Directory('${dir.path}/bko_downloads');
      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }

      final safeName = task.episodeId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final targetPath = '${downloadsDir.path}/$safeName.mp3';

      await _dio.download(
        task.audioUrl,
        targetPath,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final progress = (received / total).clamp(0.0, 1.0);
            _updateTask(
              task.episodeId,
              (t) => t.copyWith(
                progress: progress,
                fileSize: total,
              ),
            );
          }
        },
      );

      final file = File(targetPath);
      final size = await file.length();

      _updateTask(
        task.episodeId,
        (t) => t.copyWith(
          status: DownloadStatus.completed,
          progress: 1.0,
          localPath: targetPath,
          fileSize: size,
          errorMessage: null,
        ),
      );
      return true;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return false;
      _updateTask(
        task.episodeId,
        (t) => t.copyWith(
          status: DownloadStatus.error,
          errorMessage: 'Échec du téléchargement : ${e.message ?? "erreur réseau"}',
        ),
      );
      return false;
    } catch (e) {
      _updateTask(
        task.episodeId,
        (t) => t.copyWith(
          status: DownloadStatus.error,
          errorMessage: 'Erreur inattendue : $e',
        ),
      );
      return false;
    } finally {
      _cancelTokens.remove(task.episodeId);
      await _savePersistedTasks();
    }
  }

  void _updateTask(String episodeId, DownloadTask Function(DownloadTask) updater) {
    state = state.map((t) {
      if (t.episodeId == episodeId) return updater(t);
      return t;
    }).toList();
  }

  Future<void> cancelDownload(String episodeId) async {
    final token = _cancelTokens[episodeId];
    if (token != null && !token.isCancelled) {
      token.cancel('Annulé par l\'utilisateur');
    }
    _cancelTokens.remove(episodeId);

    final index = state.indexWhere((t) => t.episodeId == episodeId);
    if (index >= 0) {
      final task = state[index];
      if (task.localPath != null) {
        final file = File(task.localPath!);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }

    state = state.where((t) => t.episodeId != episodeId).toList();
    await _savePersistedTasks();
  }

  /// Interrompt et annule immédiatement tous les transferts en cours lors d'une suspension de session.
  void cancelAllActiveDownloads() {
    for (final token in _cancelTokens.values) {
      if (!token.isCancelled) {
        token.cancel('Session suspendue');
      }
    }
    _cancelTokens.clear();
  }

  Future<void> retryDownload(String episodeId) async {
    final index = state.indexWhere((t) => t.episodeId == episodeId);
    if (index < 0) return;
    final task = state[index];
    if (task.audioUrl.isEmpty) return;

    final updated = task.copyWith(
      status: DownloadStatus.downloading,
      progress: 0.0,
      errorMessage: null,
    );
    state = [
      for (final t in state)
        if (t.episodeId == episodeId) updated else t
    ];
    await _savePersistedTasks();
    _executeDownload(updated);
  }

  Future<void> deleteDownload(String episodeId) async {
    final index = state.indexWhere((t) => t.episodeId == episodeId);
    if (index < 0) return;
    final task = state[index];

    if (task.localPath != null) {
      final file = File(task.localPath!);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }

    state = state.where((t) => t.episodeId != episodeId).toList();
    await _savePersistedTasks();
  }

  Future<void> deleteTask(String episodeId) => deleteDownload(episodeId);

  Future<void> clearAllDownloads() async {
    for (final task in state) {
      if (task.localPath != null) {
        final file = File(task.localPath!);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }
    state = [];
    await _savePersistedTasks();
  }

  Future<void> deleteCompletedDownloads() async {
    final completed =
        state.where((t) => t.status == DownloadStatus.completed).toList();
    for (final task in completed) {
      if (task.localPath != null) {
        final file = File(task.localPath!);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }
    state = state.where((t) => t.status != DownloadStatus.completed).toList();
    await _savePersistedTasks();
  }

  bool isDownloaded(String episodeId) {
    return state.any(
        (t) => t.episodeId == episodeId && t.status == DownloadStatus.completed);
  }

  bool isDownloading(String episodeId) {
    return state.any((t) =>
        t.episodeId == episodeId && t.status == DownloadStatus.downloading);
  }

  void playDownloadedEpisode(WidgetRef ref, DownloadTask task) {
    if (task.status != DownloadStatus.completed || task.localPath == null) {
      return;
    }
    ref.read(activeEpisodeProvider.notifier).handlePlayOrPause(
          title: task.title,
          showName: task.podcastName,
          duration: '',
          coverUrl: task.coverUrl,
          audioUrl: task.localPath,
          videoUrl: null,
          hasAudio: true,
          hasVideo: false,
          episodeId: task.episodeId,
          podcastId: task.podcastId,
          podcastSlug: task.podcastSlug,
          episodeSlug: task.episodeSlug,
        );
  }

  /// Synchronisation de la file de téléchargement Web → Téléphone :
  /// - Récupère `GET /me/download-queue` (épisodes en statut `PENDING`)
  /// - Télécharge automatiquement chaque épisode sur l'appareil
  /// - Confirme via `PATCH /me/download-queue/:episodeId/complete`
  /// Retourne le nombre d'épisodes complétés dans la file distante.
  Future<int> syncRemoteQueue() async {
    if (_isSyncingRemote) return 0;
    final token = _readToken();
    if (token == null || token.isEmpty || !_isAuthenticated()) return 0;

    _isSyncingRemote = true;
    int completedCount = 0;
    try {
      // 1. Signaler l'appareil actif (non bloquant)
      final platformName = kIsWeb ? 'Web' : Platform.operatingSystem;
      await _apiPost(
        '/downloads/device-sync',
        {
          'deviceType': 'MOBILE',
          'deviceName': 'BKO Mobile ($platformName)',
          'osVersion': platformName,
          'appVersion': '1.0.2',
        },
        token: token,
      ).catchError((_) => null);

      // 2. Récupérer la file de téléchargements distants en attente
      final res = await _apiGet(
        '/me/download-queue',
        token: token,
        bypassCache: true,
      );
      final items = _extractList(res, const ['items', 'queue', 'downloads']);

      for (final rawItem in items) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);

        // Filtrer uniquement les éléments PENDING (ou sans champ status explicite)
        final rawStatus = item['status']?.toString().toUpperCase();
        if (rawStatus != null && rawStatus.isNotEmpty && rawStatus != 'PENDING') {
          continue;
        }

        final epRaw = item['episode'];
        final Map<String, dynamic> epMap = epRaw is Map
            ? Map<String, dynamic>.from(epRaw)
            : Map<String, dynamic>.from(item);

        final episodeId = '${item['episodeId'] ?? epMap['id'] ?? ''}'.trim();
        if (episodeId.isEmpty) continue;
        epMap['id'] = episodeId;

        try {
          bool ready = isDownloaded(episodeId);
          if (!ready && !isDownloading(episodeId)) {
            ready = await startDownload(epMap, awaitCompletion: true);
          }

          if (ready) {
            await _apiPatch(
              '/me/download-queue/$episodeId/complete',
              const {'status': 'COMPLETED'},
              token: token,
            );
            completedCount++;
          }
        } catch (err) {
          debugPrint('[DownloadNotifier] Erreur sync file distante ($episodeId): $err');
        }
      }
    } catch (e) {
      debugPrint('[DownloadNotifier] Erreur GET /me/download-queue: $e');
    } finally {
      _isSyncingRemote = false;
    }
    return completedCount;
  }

  /// Exécute la logique Smart Download :
  /// 1. Si `autoDeletePlayed` est actif, supprime les épisodes déjà écoutés.
  /// 2. Si `enabled` est actif et que les conditions réseau (`wifiOnly`) sont réunies,
  ///    télécharge automatiquement les `episodesPerShow` (1..3) derniers épisodes
  ///    non écoutés de chaque émission suivie.
  /// Retourne le nombre de nouveaux épisodes téléchargés.
  Future<int> runSmartDownloads() async {
    if (_isRunningSmartDownloads) return 0;
    final token = _readToken();
    if (token == null || token.isEmpty || !_isAuthenticated()) return 0;

    final settings = smartSettings;
    if (!settings.enabled) return 0;

    _isRunningSmartDownloads = true;
    int downloadedCount = 0;
    try {
      // 1. Récupérer l'historique d'écoute pour identifier les épisodes déjà terminés
      final completedIds = <String>{};
      try {
        final historyRes = await _apiGet(
          '/me/history',
          token: token,
          bypassCache: true,
        );
        final historyItems = _extractList(historyRes, const ['items', 'history']);
        for (final raw in historyItems) {
          if (raw is! Map) continue;
          final entry = Map<String, dynamic>.from(raw);
          if (_isHistoryEntryCompleted(entry)) {
            final epId = '${entry['episodeId'] ?? entry['episode']?['id'] ?? ''}'.trim();
            if (epId.isNotEmpty) completedIds.add(epId);
          }
        }
      } catch (e) {
        debugPrint('[SmartDownloads] Historique indisponible: $e');
      }

      // 2. Supprimer les épisodes déjà écoutés si autoDeletePlayed est activé
      if (settings.autoDeletePlayed && completedIds.isNotEmpty) {
        final toDelete = state
            .where((t) =>
                t.status == DownloadStatus.completed &&
                completedIds.contains(t.episodeId))
            .map((t) => t.episodeId)
            .toList();
        for (final epId in toDelete) {
          await deleteDownload(epId);
        }
      }

      // 3. Respecter la condition Wi-Fi uniquement avant tout téléchargement automatique
      if (settings.wifiOnly) {
        final onWifi = await _isOnWifi();
        if (!onWifi) {
          debugPrint('[SmartDownloads] Téléchargement différé : Wi-Fi requis.');
          return 0;
        }
      }

      // 4. Récupérer les émissions suivies et télécharger les N derniers épisodes non écoutés
      final followingRes = await _apiGet(
        '/me/following',
        token: token,
        bypassCache: true,
      );
      final followedShows = _extractList(followingRes, const ['items', 'podcasts', 'following']);
      final targetCount =
          SmartDownloadSettings.clampEpisodesPerShow(settings.episodesPerShow);

      for (final rawShow in followedShows) {
        if (rawShow is! Map) continue;
        final showMap = rawShow['podcast'] is Map
            ? Map<String, dynamic>.from(rawShow['podcast'] as Map)
            : Map<String, dynamic>.from(rawShow);
        final slug = '${showMap['slug'] ?? ''}'.trim();
        if (slug.isEmpty) continue;

        try {
          final podcastRes = await _apiGet(
            '/podcasts/$slug',
            token: token,
            bypassCache: false,
          );
          if (podcastRes is! Map) continue;
          final podcastData = Map<String, dynamic>.from(podcastRes);
          final rawEpisodes = (podcastData['episodes'] as List?) ?? const [];
          if (rawEpisodes.isEmpty) continue;

          final candidates = <Map<String, dynamic>>[];
          for (final rawEp in rawEpisodes) {
            if (rawEp is! Map) continue;
            final ep = Map<String, dynamic>.from(rawEp);
            final epId = '${ep['id'] ?? ''}'.trim();
            if (epId.isEmpty) continue;
            if (completedIds.contains(epId)) continue;
            if (BkoApi.extractAudioUrl(ep) == null) continue;

            // S'assurer que les métadonnées de l'émission sont présentes
            ep['podcast'] ??= {
              'id': podcastData['id'] ?? showMap['id'] ?? '',
              'slug': podcastData['slug'] ?? slug,
              'name': podcastData['name'] ?? showMap['name'] ?? '',
              'cover': podcastData['cover'] ?? showMap['cover'] ?? '',
            };
            candidates.add(ep);
          }

          // Trier du plus récent au plus ancien si les dates sont disponibles
          candidates.sort((a, b) {
            final da = DateTime.tryParse('${a['publishedAt'] ?? a['createdAt'] ?? ''}');
            final db = DateTime.tryParse('${b['publishedAt'] ?? b['createdAt'] ?? ''}');
            if (da == null && db == null) return 0;
            if (da == null) return 1;
            if (db == null) return -1;
            return db.compareTo(da);
          });

          final toEnsure = candidates.take(targetCount);
          for (final ep in toEnsure) {
            final epId = '${ep['id'] ?? ''}';
            if (isDownloaded(epId) || isDownloading(epId)) continue;
            final ok = await startDownload(
              ep,
              isSmartTrigger: true,
              awaitCompletion: true,
            );
            if (ok) downloadedCount++;
          }
        } catch (err) {
          debugPrint('[SmartDownloads] Erreur émission $slug: $err');
        }
      }
    } catch (e) {
      debugPrint('[SmartDownloads] Erreur exécution: $e');
    } finally {
      _isRunningSmartDownloads = false;
    }
    return downloadedCount;
  }

  /// Synchronisation complète : réglages Smart Download + file distante Web→Mobile + Smart Downloads.
  Future<void> syncAll() async {
    if (_ref != null) {
      await _ref!.read(smartDownloadSettingsProvider.notifier).syncFromServer();
    }
    await syncRemoteQueue();
    await runSmartDownloads();
  }

  /// Appelé lorsqu'un épisode se termine (Smart Downloads)
  Future<void> onEpisodePlaybackCompleted(
    String episodeId, {
    String? podcastSlug,
  }) async {
    final settings = smartSettings;
    if (!settings.enabled) return;

    // 1. Suppression automatique après écoute complète (libère l'espace de stockage)
    if (settings.autoDeletePlayed && isDownloaded(episodeId)) {
      debugPrint('[SmartDownloads] Suppression auto de l\'épisode écouté: $episodeId');
      await deleteDownload(episodeId);
    }

    // 2. Téléchargement automatique de l'épisode suivant de l'émission
    if (settings.autoDownloadNext &&
        podcastSlug != null &&
        podcastSlug.isNotEmpty) {
      if (settings.wifiOnly) {
        final onWifi = await _isOnWifi();
        if (!onWifi) return;
      }

      try {
        final token = _readToken();
        final podcastData = await _apiGet(
          '/podcasts/$podcastSlug',
          token: token,
          bypassCache: false,
        );
        if (podcastData is Map) {
          final episodes = (podcastData['episodes'] as List?) ?? [];
          if (episodes.isNotEmpty) {
            final currentIndex = episodes
                .indexWhere((e) => e is Map && '${e['id']}' == episodeId);
            if (currentIndex >= 0 && currentIndex + 1 < episodes.length) {
              final nextEp =
                  Map<String, dynamic>.from(episodes[currentIndex + 1] as Map);
              final nextEpId = '${nextEp['id'] ?? ''}';
              if (nextEpId.isNotEmpty &&
                  !isDownloaded(nextEpId) &&
                  !isDownloading(nextEpId)) {
                debugPrint(
                    '[SmartDownloads] Téléchargement auto de l\'épisode suivant: $nextEpId');
                await startDownload(nextEp, isSmartTrigger: true);
              }
            }
          }
        }
      } catch (err) {
        debugPrint('[SmartDownloads] Erreur téléchargement épisode suivant: $err');
      }
    }
  }

  List<dynamic> _extractList(dynamic res, List<String> keys) {
    if (res is List) return res;
    if (res is Map) {
      for (final key in keys) {
        if (res[key] is List) return res[key] as List;
      }
    }
    return const [];
  }

  bool _isHistoryEntryCompleted(Map<String, dynamic> entry) {
    if (entry['completed'] == true || entry['isCompleted'] == true) {
      return true;
    }
    final pos = (entry['positionSeconds'] as num?)?.toDouble() ?? 0.0;
    final dur = (entry['durationSeconds'] as num?)?.toDouble() ??
        (entry['episode'] is Map
            ? (entry['episode']['durationSeconds'] as num?)?.toDouble() ?? 0.0
            : 0.0);
    if (dur > 0 && (pos / dur) >= 0.90) {
      return true;
    }
    return false;
  }
}

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, List<DownloadTask>>((ref) {
  final notifier = DownloadNotifier(ref);
  // Déclencher la synchronisation au démarrage si déjà connecté
  Future.microtask(() {
    if (notifier.mounted) {
      notifier.syncAll();
    }
  });
  return notifier;
});

class DownloadLimitDialog {
  static void show(BuildContext context,
      {Future<void> Function()? onAuthenticated}) {
    DownloadLimitModal.show(context, onAuthenticated: onAuthenticated);
  }
}
