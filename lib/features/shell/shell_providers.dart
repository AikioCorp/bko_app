import '../../core/analytics/bko_posthog.dart';
import '../../core/local_discovery.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';
import '../home/recommendation_providers.dart';
import '../player/bko_audio_handler.dart';
import '../../core/network/bko_telemetry.dart';
import '../../core/services/app_review_service.dart';
import '../../core/utils/html_entity_decoder.dart';
import '../downloads/download_manager.dart';

class QueueItem {
  final String episodeId;
  final String title;
  final String showName;
  final String duration;
  final String coverUrl;
  final String? audioUrl;
  final String? videoUrl;
  final bool hasAudio;
  final bool hasVideo;
  final String podcastId;
  final String podcastSlug;
  final String episodeSlug;

  const QueueItem({
    required this.episodeId,
    required this.title,
    required this.showName,
    required this.duration,
    required this.coverUrl,
    this.audioUrl,
    this.videoUrl,
    this.hasAudio = false,
    this.hasVideo = false,
    this.podcastId = '',
    this.podcastSlug = '',
    this.episodeSlug = '',
  });

  Map<String, dynamic> toMap() => {
        'id': episodeId,
        'title': title,
        'showName': showName,
        'duration': duration,
        'cover': coverUrl,
        'audioUrl': audioUrl,
        'videoUrl': videoUrl,
        'podcast': {'id': podcastId, 'name': showName, 'slug': podcastSlug},
        'podcastSlug': podcastSlug,
        'slug': episodeSlug,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is QueueItem &&
        other.episodeId == episodeId &&
        other.title == title &&
        other.audioUrl == audioUrl &&
        other.videoUrl == videoUrl;
  }

  @override
  int get hashCode => Object.hash(episodeId, title, audioUrl, videoUrl);
}

enum PlaybackStatus {
  idle,
  loading,
  playing,
  paused,
  completed,
  error,
}

// State for Active Playback Episode
class ActiveEpisodeState {
  final bool hasActiveEpisode;
  final bool isPlaying;
  final PlaybackStatus playbackStatus;
  final String title;
  final String showName;
  final String duration;
  final String coverUrl;
  final String audioUrl;
  final String videoUrl;
  final String mode; // 'AUDIO' | 'VIDEO'
  final bool hasAudio;
  final bool hasVideo;
  final double progress;
  final Duration currentPosition;
  final Duration totalDuration;
  final String episodeId;
  final String podcastId;
  final String podcastSlug;
  final String episodeSlug;
  final double playbackSpeed;
  final DateTime? sleepTimerEndsAt;
  final List<QueueItem> queue;
  final String? errorMessage;
  final int videoSeekRequestId;
  final Duration? videoSeekTarget;

  bool get isLoading => isBuffering;
  bool get isBuffering => playbackStatus == PlaybackStatus.loading;
  bool get isPlaybackActive => playbackStatus == PlaybackStatus.playing;

  const ActiveEpisodeState({
    this.hasActiveEpisode = false,
    this.isPlaying = false,
    this.playbackStatus = PlaybackStatus.idle,
    this.title = '',
    this.showName = '',
    this.duration = '',
    this.coverUrl = '',
    this.audioUrl = '',
    this.videoUrl = '',
    this.mode = 'AUDIO',
    this.hasAudio = false,
    this.hasVideo = false,
    this.progress = 0.0,
    this.currentPosition = Duration.zero,
    this.totalDuration = Duration.zero,
    this.episodeId = '',
    this.podcastId = '',
    this.podcastSlug = '',
    this.episodeSlug = '',
    this.playbackSpeed = 1.0,
    this.sleepTimerEndsAt,
    this.queue = const [],
    this.errorMessage,
    this.videoSeekRequestId = 0,
    this.videoSeekTarget,
  });

  ActiveEpisodeState copyWith({
    bool? hasActiveEpisode,
    bool? isPlaying,
    PlaybackStatus? playbackStatus,
    String? title,
    String? showName,
    String? duration,
    String? coverUrl,
    String? audioUrl,
    String? videoUrl,
    String? mode,
    bool? hasAudio,
    bool? hasVideo,
    double? progress,
    Duration? currentPosition,
    Duration? totalDuration,
    String? episodeId,
    String? podcastId,
    String? podcastSlug,
    String? episodeSlug,
    double? playbackSpeed,
    DateTime? sleepTimerEndsAt,
    bool clearSleepTimer = false,
    List<QueueItem>? queue,
    String? errorMessage,
    bool clearError = false,
    int? videoSeekRequestId,
    Duration? videoSeekTarget,
    bool clearVideoSeekTarget = false,
  }) {
    return ActiveEpisodeState(
      hasActiveEpisode: hasActiveEpisode ?? this.hasActiveEpisode,
      isPlaying: isPlaying ?? this.isPlaying,
      playbackStatus: playbackStatus ?? this.playbackStatus,
      title: title ?? this.title,
      showName: showName ?? this.showName,
      duration: duration ?? this.duration,
      coverUrl: coverUrl ?? this.coverUrl,
      audioUrl: audioUrl ?? this.audioUrl,
      videoUrl: videoUrl ?? this.videoUrl,
      mode: mode ?? this.mode,
      hasAudio: hasAudio ?? this.hasAudio,
      hasVideo: hasVideo ?? this.hasVideo,
      progress: progress ?? this.progress,
      currentPosition: currentPosition ?? this.currentPosition,
      totalDuration: totalDuration ?? this.totalDuration,
      episodeId: episodeId ?? this.episodeId,
      podcastId: podcastId ?? this.podcastId,
      podcastSlug: podcastSlug ?? this.podcastSlug,
      episodeSlug: episodeSlug ?? this.episodeSlug,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      sleepTimerEndsAt:
          clearSleepTimer ? null : (sleepTimerEndsAt ?? this.sleepTimerEndsAt),
      queue: queue ?? this.queue,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      videoSeekRequestId: videoSeekRequestId ?? this.videoSeekRequestId,
      videoSeekTarget: clearVideoSeekTarget
          ? null
          : (videoSeekTarget ?? this.videoSeekTarget),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ActiveEpisodeState &&
        other.hasActiveEpisode == hasActiveEpisode &&
        other.isPlaying == isPlaying &&
        other.playbackStatus == playbackStatus &&
        other.title == title &&
        other.showName == showName &&
        other.duration == duration &&
        other.coverUrl == coverUrl &&
        other.audioUrl == audioUrl &&
        other.videoUrl == videoUrl &&
        other.mode == mode &&
        other.hasAudio == hasAudio &&
        other.hasVideo == hasVideo &&
        other.progress == progress &&
        other.currentPosition == currentPosition &&
        other.totalDuration == totalDuration &&
        other.episodeId == episodeId &&
        other.podcastId == podcastId &&
        other.podcastSlug == podcastSlug &&
        other.episodeSlug == episodeSlug &&
        other.playbackSpeed == playbackSpeed &&
        other.sleepTimerEndsAt == sleepTimerEndsAt &&
        listEquals(other.queue, queue) &&
        other.errorMessage == errorMessage &&
        other.videoSeekRequestId == videoSeekRequestId &&
        other.videoSeekTarget == videoSeekTarget;
  }

  @override
  int get hashCode => Object.hash(
        hasActiveEpisode,
        isPlaying,
        playbackStatus,
        episodeId,
        currentPosition,
        totalDuration,
        mode,
        Object.hashAll(queue),
        videoSeekRequestId,
        videoSeekTarget,
      );
}

final audioHandlerProvider = Provider<BkoAudioHandler>((ref) {
  throw StateError(
      'BkoAudioHandler must be provided during application startup.');
});

class ActiveEpisodeNotifier extends StateNotifier<ActiveEpisodeState> {
  final BkoAudioHandler _audioHandler;
  final Ref? _ref;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _sleepTimer;
  Timer? _heartbeatTimer;
  String? _telemetrySessionId;
  int _lastProgressSec = 0;
  DateTime? _lastTickTime;
  bool _isFetchingUpNext = false;
  String? _lastCompletedEpisodeId;
  final Set<String> _sessionPlayedEpisodeIds = {};

  ActiveEpisodeNotifier(this._audioHandler, {Ref? ref})
      : _ref = ref,
        super(const ActiveEpisodeState()) {
    _subscriptions
        .add(_audioHandler.positionStream.listen(_onPosition, onError: (_) {}));
    _subscriptions
        .add(_audioHandler.durationStream.listen(_onDuration, onError: (_) {}));
    _subscriptions.add(_audioHandler.playerStateStream.listen(
      (playerState) {
        if (!mounted) return;
        if (state.mode == 'AUDIO' && state.hasActiveEpisode) {
          PlaybackStatus newStatus;
          if (playerState.processingState == ProcessingState.loading ||
              playerState.processingState == ProcessingState.buffering) {
            newStatus = PlaybackStatus.loading;
          } else if (playerState.processingState == ProcessingState.completed) {
            newStatus = PlaybackStatus.completed;
            if (_telemetrySessionId != null && state.episodeId.isNotEmpty) {
              _trackListeningEvent(
                sessionId: _telemetrySessionId!,
                episodeId: state.episodeId,
                eventType: 'complete',
                positionSeconds: state.currentPosition.inSeconds,
                playbackRate: state.playbackSpeed,
              );
            }
            if (state.episodeId.isNotEmpty) {
              _ref?.read(downloadProvider.notifier).onEpisodePlaybackCompleted(
                    state.episodeId,
                    podcastSlug: state.podcastSlug,
                  );
            }
          } else if (playerState.processingState == ProcessingState.idle) {
            newStatus = PlaybackStatus.idle;
          } else if (playerState.playing) {
            newStatus = PlaybackStatus.playing;
            _lastTickTime ??= DateTime.now();
          } else {
            newStatus = PlaybackStatus.paused;
            _lastTickTime = null;
          }

          if (playerState.processingState == ProcessingState.completed) {
            _lastTickTime = null;
          }

          state = state.copyWith(
            isPlaying: playerState.playing,
            playbackStatus: newStatus,
          );
          // Auto-advance to next queued track or intelligent up-next on completion
          if (playerState.processingState == ProcessingState.completed) {
            unawaited(_advanceAfterCompletion(
              finishedEpisodeId: state.episodeId,
              previousMode: 'AUDIO',
            ));
          }
        }
      },
      onError: (_) {
        if (!mounted) return;
        if (state.mode == 'AUDIO' && state.hasActiveEpisode) {
          state = state.copyWith(
            isPlaying: false,
            playbackStatus: PlaybackStatus.error,
            errorMessage: 'Erreur de lecture audio. Réessayez.',
          );
        }
      },
    ));
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    if (state.mode != 'AUDIO' || !state.hasActiveEpisode) return;
    if (position.inSeconds == state.currentPosition.inSeconds &&
        state.currentPosition != Duration.zero) {
      return;
    }

    var total = state.totalDuration;
    if (total == Duration.zero) {
      final playerDur = _audioHandler.duration;
      if (playerDur != null && playerDur > Duration.zero) {
        total = playerDur;
      }
    }

    state = state.copyWith(
      currentPosition: position,
      totalDuration: total,
      progress: _progress(position, total),
    );
  }

  void _onDuration(Duration? duration) {
    if (!mounted) return;
    if (duration == null ||
        duration == Duration.zero ||
        !state.hasActiveEpisode) {
      return;
    }
    if (duration == state.totalDuration) return;
    state = state.copyWith(
      totalDuration: duration,
      progress: _progress(state.currentPosition, duration),
    );
  }

  void _trackListeningEvent({
    required String sessionId,
    required String episodeId,
    required String eventType,
    required int positionSeconds,
    int deltaSeconds = 0,
    double playbackRate = 1.0,
    String? recommendationId,
    String? sectionId,
  }) {
    final auth = _ref?.read(authProvider);
    BkoTelemetryService().trackListeningEvent(
      sessionId: sessionId,
      episodeId: episodeId,
      eventType: eventType,
      positionSeconds: positionSeconds,
      deltaSeconds: deltaSeconds,
      playbackRate: playbackRate,
      recommendationId: recommendationId,
      sectionId: sectionId,
      token: auth?.token,
      userId: auth?.user?['id']?.toString(),
    );
  }

  void _startHeartbeat(String epId,
      {String? recommendationId, String? sectionId}) {
    _heartbeatTimer?.cancel();
    _lastTickTime = DateTime.now();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (!state.isPlaying ||
          !state.hasActiveEpisode ||
          _telemetrySessionId == null) {
        _lastTickTime = null;
        return;
      }
      final curPos = state.currentPosition.inSeconds;
      final now = DateTime.now();
      if (_lastTickTime == null) {
        _lastTickTime = now;
        _lastProgressSec = curPos;
        return;
      }

      final wallClockSec =
          now.difference(_lastTickTime!).inMilliseconds / 1000.0;
      final contentDelta = curPos - _lastProgressSec;
      final speed = state.playbackSpeed > 0 ? state.playbackSpeed : 1.0;

      // Seul un défilement continu normal (0 < contentDelta <= 25) est comptabilisé
      if (contentDelta > 0 && contentDelta <= 25 && wallClockSec > 0) {
        // Le temps écouté réel est strictement borné par l'horloge murale ET le contenu / vitesse
        final wallClockDelta = min(wallClockSec, contentDelta / speed).round();
        if (wallClockDelta > 0) {
          _trackListeningEvent(
            sessionId: _telemetrySessionId!,
            episodeId: epId,
            eventType: 'progress',
            positionSeconds: curPos,
            deltaSeconds: wallClockDelta,
            playbackRate: speed,
            recommendationId: recommendationId,
            sectionId: sectionId,
          );
        }
      }
      _lastTickTime = now;
      _lastProgressSec = curPos;
    });
  }

  int _playRequest = 0;

  Future<Duration> _remotePosition(String episodeId, Duration duration) async {
    final auth = _ref?.read(authProvider);
    if (episodeId.isEmpty || auth?.isAuthenticated != true) return Duration.zero;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('bko_pref_resume_position') == false) return Duration.zero;
      final data = await BkoApi.get(
        '/me/resume/${Uri.encodeComponent(episodeId)}',
        token: auth!.token,
        bypassCache: true,
      ).timeout(const Duration(seconds: 2));
      if (data is Map && data['completed'] != true) {
        final seconds = data['positionSeconds'];
        if (seconds is num && seconds.isFinite && seconds > 0 &&
            (duration == Duration.zero || seconds < duration.inSeconds)) {
          return Duration(seconds: seconds.floor());
        }
      }
    } catch (_) {
      // Offline playback can start immediately after the lookup times out.
    }
    return Duration.zero;
  }

  Future<bool> playEpisode({
    required String title,
    required String showName,
    required String duration,
    required String coverUrl,
    String? audioUrl,
    String? videoUrl,
    bool? hasAudio,
    bool? hasVideo,
    String? initialMode,
    Duration? initialPosition,
    String? episodeId,
    String? podcastId,
    String? podcastSlug,
    String? episodeSlug,
    List<QueueItem>? newQueue,
    String? batchId,
    String? sectionId,
    String? sectionSlug,
    String? recommendationId,
  }) async {
    final request = ++_playRequest;
    title = decodeHtmlEntities(title);
    showName = decodeHtmlEntities(showName);
    final audioSource = _validUri(audioUrl);
    final videoSource = _validUri(videoUrl);
    final bool audioAvail = hasAudio ?? audioSource != null;
    final bool videoAvail = hasVideo ?? videoSource != null;
    final String targetMode = initialMode ?? (audioAvail ? 'AUDIO' : 'VIDEO');

    if ((targetMode == 'AUDIO' && audioSource == null) ||
        (targetMode == 'VIDEO' && videoSource == null)) {
      state = ActiveEpisodeState(
        title: title,
        showName: showName,
        duration: duration,
        coverUrl: coverUrl,
        audioUrl: audioUrl ?? '',
        videoUrl: videoUrl ?? '',
        hasAudio: audioAvail,
        hasVideo: videoAvail,
        episodeId: episodeId ?? '',
        podcastId: podcastId ?? '',
        podcastSlug: podcastSlug ?? '',
        episodeSlug: episodeSlug ?? '',
        queue: newQueue ?? state.queue,
        playbackSpeed: state.playbackSpeed,
        errorMessage: targetMode == 'AUDIO'
            ? 'Cet épisode ne propose pas de piste audio disponible.'
            : 'Cet épisode ne propose pas de vidéo disponible.',
      );
      return false;
    }

    final totalDur = _parseDuration(duration);
    final epId = episodeId ?? '';
    final position = initialPosition ?? await _remotePosition(epId, totalDur);
    if (request != _playRequest || !mounted) return false;
    final startPos = position.isNegative ? Duration.zero : position;

    // Initialiser une nouvelle session d'écoute pour la télémétrie
    _telemetrySessionId = BkoTelemetryService().generateSessionId();
    _lastProgressSec = startPos.inSeconds;
    _lastCompletedEpisodeId = null;
    if (epId.isNotEmpty) {
      _sessionPlayedEpisodeIds.add(epId);
      if (_sessionPlayedEpisodeIds.length > 50) {
        _sessionPlayedEpisodeIds.remove(_sessionPlayedEpisodeIds.first);
      }
    }

    if (epId.isNotEmpty) {
      _trackListeningEvent(
        sessionId: _telemetrySessionId!,
        episodeId: epId,
        eventType: 'start',
        positionSeconds: startPos.inSeconds,
        playbackRate: state.playbackSpeed,
        recommendationId: recommendationId,
        sectionId: sectionId,
      );
      _startHeartbeat(epId,
          recommendationId: recommendationId, sectionId: sectionId);
    }

    state = ActiveEpisodeState(
      hasActiveEpisode: true,
      isPlaying: false,
      playbackStatus: PlaybackStatus.loading,
      title: title,
      showName: showName,
      duration: duration,
      coverUrl: coverUrl,
      audioUrl: audioUrl ?? '',
      videoUrl: videoUrl ?? '',
      mode: targetMode,
      hasAudio: audioAvail,
      hasVideo: videoAvail,
      progress: _progress(startPos, totalDur),
      currentPosition: startPos,
      totalDuration: totalDur,
      episodeId: epId,
      podcastId: podcastId ?? '',
      podcastSlug: podcastSlug ?? '',
      episodeSlug: episodeSlug ?? '',
      playbackSpeed: state.playbackSpeed,
      sleepTimerEndsAt: state.sleepTimerEndsAt,
      queue: newQueue ?? state.queue,
      errorMessage: null,
      videoSeekRequestId: targetMode == 'VIDEO' && startPos > Duration.zero
          ? state.videoSeekRequestId + 1
          : 0,
      videoSeekTarget:
          targetMode == 'VIDEO' && startPos > Duration.zero ? startPos : null,
    );

    if (targetMode == 'AUDIO') {
      try {
        debugPrint(
            '[ActiveEpisodeNotifier] Loading audio for "$title" from $audioSource');
        await _audioHandler.load(
          item: MediaItem(
            id: epId.isNotEmpty ? epId : audioSource.toString(),
            album: showName,
            title: title,
            artist: showName,
            duration: totalDur == Duration.zero ? null : totalDur,
            artUri: _validUri(coverUrl),
          ),
          source: audioSource!,
          initialPosition: startPos,
        );
        if (state.playbackSpeed != 1.0) {
          await _audioHandler.setSpeed(state.playbackSpeed);
        }
      } catch (e, st) {
        debugPrint('[ActiveEpisodeNotifier] Playback load error: $e\n$st');
        state = state.copyWith(
          hasActiveEpisode: false,
          isPlaying: false,
          playbackStatus: PlaybackStatus.error,
          errorMessage:
              'Impossible de lire cette piste audio. Réessayez dans un instant.',
        );
        return false;
      }
    } else {
      await _audioHandler.pause();
    }
    unawaited(BkoPosthog.capture('episode_played', properties: {
      'episodeId': epId,
      'podcastId': podcastId ?? '',
      'mode': targetMode,
    }));
    unawaited(_ref?.read(localDiscoveryProvider).record({
      'id': episodeId,
      'podcast': {
        if (podcastId != null && podcastId.isNotEmpty) 'id': podcastId,
        'slug': podcastSlug,
        'name': showName,
      },
    }, listened: true));
    return true;
  }

  /// Inserts an episode immediately after the current playing track ("Lire ensuite")
  void playNext(QueueItem item) {
    if (!state.hasActiveEpisode || state.episodeId.isEmpty) {
      playEpisode(
        title: item.title,
        showName: item.showName,
        duration: item.duration,
        coverUrl: item.coverUrl,
        audioUrl: item.audioUrl,
        videoUrl: item.videoUrl,
        hasAudio: item.hasAudio,
        hasVideo: item.hasVideo,
        episodeId: item.episodeId,
        podcastId: item.podcastId,
        podcastSlug: item.podcastSlug,
        episodeSlug: item.episodeSlug,
      );
      return;
    }
    state = state.copyWith(
      queue: [item, ...state.queue],
    );
  }

  /// Adds an episode to the end of the playback queue ("Ajouter à la file")
  void addToQueue(QueueItem item) {
    if (!state.hasActiveEpisode || state.episodeId.isEmpty) {
      playEpisode(
        title: item.title,
        showName: item.showName,
        duration: item.duration,
        coverUrl: item.coverUrl,
        audioUrl: item.audioUrl,
        videoUrl: item.videoUrl,
        hasAudio: item.hasAudio,
        hasVideo: item.hasVideo,
        episodeId: item.episodeId,
        podcastId: item.podcastId,
        podcastSlug: item.podcastSlug,
        episodeSlug: item.episodeSlug,
      );
      return;
    }
    state = state.copyWith(
      queue: [...state.queue, item],
    );
  }

  /// Removes an item from the queue by index
  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    final updated = List<QueueItem>.from(state.queue)..removeAt(index);
    state = state.copyWith(queue: updated);
  }

  /// Reorders items in the queue
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    final updated = List<QueueItem>.from(state.queue);
    int destIndex = newIndex;
    if (destIndex > oldIndex) destIndex -= 1;
    final item = updated.removeAt(oldIndex);
    updated.insert(destIndex, item);
    state = state.copyWith(queue: updated);
  }

  /// Clears all upcoming items in the queue
  void clearQueue() {
    state = state.copyWith(queue: const []);
  }

  /// Arrête immédiatement la lecture audio/vidéo et réinitialise l'état du lecteur.
  Future<void> stopAndClear() async {
    _playRequest++;
    _heartbeatTimer?.cancel();
    _sleepTimer?.cancel();
    try {
      await _audioHandler.stop();
    } catch (_) {}
    state = const ActiveEpisodeState();
  }

  /// Plays the next item in the queue, or stops if queue is empty
  Future<bool> playNextInQueue() async {
    if (state.queue.isEmpty) {
      return false;
    }
    final nextItem = state.queue.first;
    final remainingQueue = state.queue.sublist(1);
    return playEpisode(
      title: nextItem.title,
      showName: nextItem.showName,
      duration: nextItem.duration,
      coverUrl: nextItem.coverUrl,
      audioUrl: nextItem.audioUrl,
      videoUrl: nextItem.videoUrl,
      hasAudio: nextItem.hasAudio,
      hasVideo: nextItem.hasVideo,
      episodeId: nextItem.episodeId,
      podcastId: nextItem.podcastId,
      podcastSlug: nextItem.podcastSlug,
      episodeSlug: nextItem.episodeSlug,
      newQueue: remainingQueue,
    );
  }

  /// Enchaîne automatiquement à la fin d'un épisode : file d'attente d'abord,
  /// puis recommandation intelligente GET /recommendations/up-next/:episodeId.
  Future<bool> _advanceAfterCompletion({
    required String finishedEpisodeId,
    required String previousMode,
  }) async {
    if (finishedEpisodeId.isNotEmpty &&
        _lastCompletedEpisodeId == finishedEpisodeId) {
      return false;
    }
    if (finishedEpisodeId.isNotEmpty) {
      _lastCompletedEpisodeId = finishedEpisodeId;
    }

    final reviewService =
        _ref?.read(appReviewServiceProvider) ?? AppReviewService.instance;
    unawaited(reviewService.recordCompletedListen(isPlaybackActive: false));

    if (state.queue.isNotEmpty) {
      return playNextInQueue();
    }

    if (finishedEpisodeId.isEmpty) return false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final autoPlayEnabled = prefs.getBool('bko_pref_autoplay_next') ?? true;
      if (!autoPlayEnabled) return false;
    } catch (_) {
      // En cas d'indisponibilité de SharedPreferences, l'auto-play reste actif par défaut.
    }

    return playUpNextRecommendation(
      finishedEpisodeId,
      preferredMode: previousMode,
    );
  }

  /// Appelle GET /recommendations/up-next/:episodeId et lance automatiquement l'épisode suivant.
  Future<bool> playUpNextRecommendation(
    String finishedEpisodeId, {
    String? preferredMode,
  }) async {
    if (!mounted || _isFetchingUpNext || finishedEpisodeId.trim().isEmpty) {
      return false;
    }
    _isFetchingUpNext = true;
    try {
      final auth = _ref?.read(authProvider);
      final token = (auth != null && auth.isAuthenticated) ? auth.token : null;
      final localDiscovery = _ref?.read(localDiscoveryProvider);

      final nextEp = await fetchUpNextRecommendation(
        episodeId: finishedEpisodeId,
        token: token,
        localDiscovery: localDiscovery,
        extraExcludedIds: _sessionPlayedEpisodeIds,
      );
      if (!mounted || nextEp == null) return false;

      // Ne pas écraser une lecture que l'utilisateur vient de lancer manuellement.
      if (state.episodeId != finishedEpisodeId ||
          state.playbackStatus != PlaybackStatus.completed) {
        return false;
      }

      final nextId = '${nextEp['id'] ?? ''}'.trim();
      if (nextId.isEmpty) return false;

      final podcast =
          nextEp['podcast'] is Map ? nextEp['podcast'] as Map : null;
      final durationSec = nextEp['durationSeconds'] as num? ?? 0;
      final durationLabel =
          durationSec > 0 ? '${(durationSec / 60).round()} min' : '';
      final audioUrl = BkoApi.extractAudioUrl(nextEp);
      final videoUrl = BkoApi.extractVideoUrl(nextEp);

      String? localAudio;
      if (_ref != null) {
        final downloads = _ref!.read(downloadProvider);
        final task = downloads.cast<DownloadTask?>().firstWhere(
              (t) => t?.episodeId == nextId,
              orElse: () => null,
            );
        if (task?.status == DownloadStatus.completed) {
          localAudio = task?.localPath;
        }
      }

      final effectiveAudio = localAudio ?? audioUrl;
      final hasAudio = effectiveAudio != null && effectiveAudio.isNotEmpty;
      final hasVideo = videoUrl != null && videoUrl.isNotEmpty;
      if (!hasAudio && !hasVideo) return false;

      final targetMode =
          (preferredMode == 'VIDEO' && hasVideo)
              ? 'VIDEO'
              : (hasAudio ? 'AUDIO' : 'VIDEO');

      final played = await playEpisode(
        title: decodeHtmlEntities(nextEp['title'], fallback: 'Épisode'),
        showName: decodeHtmlEntities(podcast?['name'] ?? nextEp['showName']),
        duration: durationLabel,
        coverUrl: BkoApi.extractCoverUrl(nextEp) ??
            '${nextEp['cover'] ?? podcast?['cover'] ?? ''}',
        audioUrl: effectiveAudio,
        videoUrl: videoUrl,
        hasAudio: hasAudio,
        hasVideo: hasVideo,
        initialMode: targetMode,
        episodeId: nextId,
        podcastId: '${nextEp['podcastId'] ?? podcast?['id'] ?? ''}',
        podcastSlug: '${podcast?['slug'] ?? nextEp['podcastSlug'] ?? ''}',
        episodeSlug: '${nextEp['slug'] ?? ''}',
      );

      if (played) {
        unawaited(BkoPosthog.capture('up_next_autoplay', properties: {
          'fromEpisodeId': finishedEpisodeId,
          'toEpisodeId': nextId,
          'mode': targetMode,
        }));
      }
      return played;
    } catch (_) {
      return false;
    } finally {
      _isFetchingUpNext = false;
    }
  }

  /// Sets playback speed (e.g. 0.75, 1.0, 1.25, 1.5, 2.0)
  Future<void> setPlaybackSpeed(double speed) async {
    _lastTickTime = state.isPlaying ? DateTime.now() : null;
    state = state.copyWith(playbackSpeed: speed);
    if (state.mode == 'AUDIO') {
      await _audioHandler.setSpeed(speed);
    }
  }

  /// Relative seek forward or backward in seconds (e.g. -15 or +30)
  Future<void> seekRelative(int seconds) async {
    final current = state.currentPosition;
    final target = current + Duration(seconds: seconds);
    final bounded = target < Duration.zero
        ? Duration.zero
        : (state.totalDuration > Duration.zero && target > state.totalDuration
            ? state.totalDuration
            : target);
    await seek(bounded);
  }

  /// Sets a sleep timer that will pause playback when elapsed
  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (duration == null || duration <= Duration.zero) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }

    state = state.copyWith(
      sleepTimerEndsAt: DateTime.now().add(duration),
    );

    _sleepTimer = Timer(duration, () async {
      if (state.isPlaying) {
        await pause();
      }
      state = state.copyWith(clearSleepTimer: true);
    });
  }

  Future<bool> setMode(String newMode) async {
    if (newMode == state.mode) return true;
    if (newMode == 'VIDEO' && !state.hasVideo) return false;
    if (newMode == 'AUDIO' && !state.hasAudio) return false;

    final wasPlaying = state.isPlaying;
    final currentPos = state.currentPosition;
    final targetEpisodeId = state.episodeId;

    if (newMode == 'AUDIO') {
      final source = _validUri(state.audioUrl);
      if (source == null) return false;
      state = state.copyWith(
        mode: 'AUDIO',
        isPlaying: false,
        playbackStatus: PlaybackStatus.loading,
        clearError: true,
      );
      try {
        await _audioHandler.load(
          item: MediaItem(
            id: targetEpisodeId.isNotEmpty
                ? targetEpisodeId
                : source.toString(),
            album: state.showName,
            title: state.title,
            artist: state.showName,
            duration: state.totalDuration == Duration.zero
                ? null
                : state.totalDuration,
            artUri: _validUri(state.coverUrl),
          ),
          source: source,
          initialPosition: currentPos,
        );
        if (state.playbackSpeed != 1.0) {
          await _audioHandler.setSpeed(state.playbackSpeed);
        }
        if (wasPlaying) {
          await _audioHandler.play();
        }
      } catch (_) {
        state = state.copyWith(
          isPlaying: false,
          playbackStatus: PlaybackStatus.error,
          errorMessage:
              'La piste audio n’a pas pu être chargée. Réessayez plus tard.',
        );
        return false;
      }
    } else {
      await _audioHandler.pause();
      final newSeekReqId = state.videoSeekRequestId + 1;
      state = state.copyWith(
        mode: 'VIDEO',
        isPlaying: false,
        playbackStatus: PlaybackStatus.loading,
        videoSeekRequestId: newSeekReqId,
        videoSeekTarget: currentPos,
        clearError: true,
      );
    }
    return true;
  }

  void pauseVideo() {
    if (state.mode == 'VIDEO' && state.isPlaying) {
      _lastTickTime = null;
      state = state.copyWith(
        isPlaying: false,
        playbackStatus: PlaybackStatus.paused,
      );
    }
  }

  void onVideoProgress(Duration current, Duration? total) {
    if (!mounted || state.mode != 'VIDEO' || !state.hasActiveEpisode) return;
    final effectiveTotal = (total != null && total > Duration.zero)
        ? total
        : (state.totalDuration > Duration.zero
            ? state.totalDuration
            : Duration.zero);
    state = state.copyWith(
      currentPosition: current,
      totalDuration: effectiveTotal,
      progress: _progress(current, effectiveTotal),
    );
  }

  void onVideoStateChanged({required bool isPlaying, PlaybackStatus? status}) {
    if (!mounted || state.mode != 'VIDEO' || !state.hasActiveEpisode) return;
    final newStatus =
        status ?? (isPlaying ? PlaybackStatus.playing : PlaybackStatus.paused);
    if (isPlaying) {
      _lastTickTime ??= DateTime.now();
    } else {
      _lastTickTime = null;
    }
    state = state.copyWith(
      isPlaying: isPlaying,
      playbackStatus: newStatus,
    );
  }

  void onVideoEnded() {
    if (!mounted || state.mode != 'VIDEO' || !state.hasActiveEpisode) return;
    final completedEpisodeId = state.episodeId;
    _lastTickTime = null;
    if (_telemetrySessionId != null && completedEpisodeId.isNotEmpty) {
      _trackListeningEvent(
        sessionId: _telemetrySessionId!,
        episodeId: completedEpisodeId,
        eventType: 'complete',
        positionSeconds: state.currentPosition.inSeconds,
        playbackRate: state.playbackSpeed,
      );
    }
    if (completedEpisodeId.isNotEmpty) {
      _ref?.read(downloadProvider.notifier).onEpisodePlaybackCompleted(
            completedEpisodeId,
            podcastSlug: state.podcastSlug,
          );
    }
    state = state.copyWith(
      isPlaying: false,
      playbackStatus: PlaybackStatus.completed,
    );
    unawaited(_advanceAfterCompletion(
      finishedEpisodeId: completedEpisodeId,
      previousMode: 'VIDEO',
    ));
  }

  void onVideoError(String message) {
    if (!mounted || state.mode != 'VIDEO' || !state.hasActiveEpisode) return;
    _lastTickTime = null;
    state = state.copyWith(
      isPlaying: false,
      playbackStatus: PlaybackStatus.error,
      errorMessage: message,
    );
  }

  Future<void> pause() async {
    if (!state.hasActiveEpisode || !state.isPlaying) return;
    if (state.mode == 'VIDEO') {
      pauseVideo();
    } else {
      await _audioHandler.pause();
      _lastTickTime = null;
      if (_telemetrySessionId != null && state.episodeId.isNotEmpty) {
        _trackListeningEvent(
          sessionId: _telemetrySessionId!,
          episodeId: state.episodeId,
          eventType: 'pause',
          positionSeconds: state.currentPosition.inSeconds,
          deltaSeconds: 0,
          playbackRate: state.playbackSpeed,
        );
      }
      state = state.copyWith(
        isPlaying: false,
        playbackStatus: PlaybackStatus.paused,
      );
    }
  }

  Future<void> togglePlayPause() async {
    if (!state.hasActiveEpisode) return;
    if (state.mode == 'VIDEO') {
      final nextPlaying = !state.isPlaying;
      state = state.copyWith(
        isPlaying: nextPlaying,
        playbackStatus:
            nextPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
      );
    } else {
      if (state.isPlaying) {
        await _audioHandler.pause();
        _lastTickTime = null;
        if (_telemetrySessionId != null && state.episodeId.isNotEmpty) {
          _trackListeningEvent(
            sessionId: _telemetrySessionId!,
            episodeId: state.episodeId,
            eventType: 'pause',
            positionSeconds: state.currentPosition.inSeconds,
            deltaSeconds: 0,
            playbackRate: state.playbackSpeed,
          );
        }
        state = state.copyWith(
          isPlaying: false,
          playbackStatus: PlaybackStatus.paused,
        );
      } else {
        _lastTickTime = DateTime.now();
        await _audioHandler.play();
        state = state.copyWith(
          isPlaying: true,
          playbackStatus: PlaybackStatus.playing,
        );
      }
    }
  }

  /// Unified action handler for all play/pause buttons across the app.
  /// Guarantees that:
  /// - Current playing episode -> pauses without reloading
  /// - Current paused episode -> resumes at exact position without reloading
  /// - Current buffering episode -> ignores repeated taps to prevent race conditions
  /// - Current errored episode -> retries loading
  /// - Different episode -> stops previous and loads new track cleanly
  Future<void> handlePlayOrPause({
    required String episodeId,
    required String title,
    required String showName,
    required String duration,
    required String coverUrl,
    String? audioUrl,
    String? videoUrl,
    bool? hasAudio,
    bool? hasVideo,
    String? initialMode,
    Duration? initialPosition,
    String? podcastId,
    String? podcastSlug,
    String? episodeSlug,
    List<QueueItem>? newQueue,
    String? batchId,
    String? sectionId,
    String? sectionSlug,
    String? recommendationId,
  }) async {
    // 1. If currently active episode
    if (state.hasActiveEpisode &&
        state.episodeId.isNotEmpty &&
        state.episodeId == episodeId) {
      if (state.playbackStatus == PlaybackStatus.loading) {
        // Buffering / loading in progress: ignore to prevent race condition
        return;
      }
      if (state.playbackStatus == PlaybackStatus.error) {
        // Retry
        await playEpisode(
          title: title,
          showName: showName,
          duration: duration,
          coverUrl: coverUrl,
          audioUrl: audioUrl ?? state.audioUrl,
          videoUrl: videoUrl ?? state.videoUrl,
          hasAudio: hasAudio ?? state.hasAudio,
          hasVideo: hasVideo ?? state.hasVideo,
          initialMode: initialMode ?? state.mode,
          initialPosition: initialPosition,
          episodeId: episodeId,
          podcastId: podcastId ?? state.podcastId,
          podcastSlug: podcastSlug ?? state.podcastSlug,
          episodeSlug: episodeSlug ?? state.episodeSlug,
          newQueue: newQueue,
          batchId: batchId,
          sectionId: sectionId,
          sectionSlug: sectionSlug,
          recommendationId: recommendationId,
        );
        return;
      }
      // Toggle at exact current position
      await togglePlayPause();
      return;
    }

    // 2. Different episode or none active: start loading and playing
    await playEpisode(
      title: title,
      showName: showName,
      duration: duration,
      coverUrl: coverUrl,
      audioUrl: audioUrl,
      videoUrl: videoUrl,
      hasAudio: hasAudio,
      hasVideo: hasVideo,
      initialMode: initialMode,
      initialPosition: initialPosition,
      episodeId: episodeId,
      podcastId: podcastId,
      podcastSlug: podcastSlug,
      episodeSlug: episodeSlug,
      newQueue: newQueue,
      batchId: batchId,
      sectionId: sectionId,
      sectionSlug: sectionSlug,
      recommendationId: recommendationId,
    );
  }

  Future<void> seek(Duration position) async {
    final bounded =
        state.totalDuration == Duration.zero || position <= state.totalDuration
            ? position
            : state.totalDuration;
    _lastProgressSec = bounded.inSeconds;
    _lastTickTime = state.isPlaying ? DateTime.now() : null;
    if (_telemetrySessionId != null && state.episodeId.isNotEmpty) {
      _trackListeningEvent(
        sessionId: _telemetrySessionId!,
        episodeId: state.episodeId,
        eventType: 'seek',
        positionSeconds: bounded.inSeconds,
        deltaSeconds: 0,
        playbackRate: state.playbackSpeed,
      );
    }
    final nextSeekId = state.videoSeekRequestId + 1;
    state = state.copyWith(
      currentPosition: bounded,
      progress: _progress(bounded, state.totalDuration),
      videoSeekRequestId: nextSeekId,
      videoSeekTarget: bounded,
    );
    if (state.mode == 'AUDIO') {
      await _audioHandler.seek(bounded);
    }
  }

  Future<void> stop() async {
    _playRequest++;
    _heartbeatTimer?.cancel();
    _lastTickTime = null;
    if (_telemetrySessionId != null && state.episodeId.isNotEmpty) {
      _trackListeningEvent(
        sessionId: _telemetrySessionId!,
        episodeId: state.episodeId,
        eventType: 'pause',
        positionSeconds: state.currentPosition.inSeconds,
        deltaSeconds: 0,
        playbackRate: state.playbackSpeed,
      );
    }
    await _audioHandler.stop();
    state = const ActiveEpisodeState();
  }

  static Uri? _validUri(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final clean = raw
        .trim()
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    final uri = Uri.tryParse(clean);
    if (uri != null &&
        (uri.scheme == 'https' ||
            uri.scheme == 'http' ||
            uri.scheme == 'file')) {
      return uri;
    }
    try {
      final file = File(clean);
      if (file.existsSync()) {
        return file.uri;
      }
    } catch (_) {}
    return null;
  }

  static Duration _parseDuration(dynamic value) {
    if (value == null) return Duration.zero;
    if (value is Duration) return value;
    if (value is num) return Duration(seconds: value.toInt());

    final str = value.toString().trim();
    if (str.isEmpty) return Duration.zero;

    final numeric = double.tryParse(str);
    if (numeric != null && numeric > 0) {
      return Duration(seconds: numeric.round());
    }

    if (str.contains(':')) {
      final parts =
          str.split(':').map((p) => int.tryParse(p.trim()) ?? 0).toList();
      if (parts.length == 3) {
        return Duration(hours: parts[0], minutes: parts[1], seconds: parts[2]);
      } else if (parts.length == 2) {
        return Duration(minutes: parts[0], seconds: parts[1]);
      }
    }

    int hours = 0;
    int minutes = 0;
    int seconds = 0;

    final hourMatch =
        RegExp(r'(\d+)\s*(?:h|heure|heures)\b', caseSensitive: false)
            .firstMatch(str);
    if (hourMatch != null) {
      hours = int.tryParse(hourMatch.group(1)!) ?? 0;
    }

    final minMatch =
        RegExp(r'(\d+)\s*(?:m|min|minute|minutes)\b', caseSensitive: false)
            .firstMatch(str);
    if (minMatch != null) {
      minutes = int.tryParse(minMatch.group(1)!) ?? 0;
    }

    final secMatch =
        RegExp(r'(\d+)\s*(?:s|sec|seconde|secondes)\b', caseSensitive: false)
            .firstMatch(str);
    if (secMatch != null) {
      seconds = int.tryParse(secMatch.group(1)!) ?? 0;
    }

    if (hours > 0 || minutes > 0 || seconds > 0) {
      return Duration(hours: hours, minutes: minutes, seconds: seconds);
    }

    return Duration.zero;
  }

  static double _progress(Duration position, Duration total) {
    if (total.inMilliseconds == 0) return 0;
    return (position.inMilliseconds / total.inMilliseconds)
        .clamp(0, 1)
        .toDouble();
  }

  @override
  void dispose() {
    _playRequest++;
    _sleepTimer?.cancel();
    _heartbeatTimer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }
}

final activeEpisodeProvider =
    StateNotifierProvider<ActiveEpisodeNotifier, ActiveEpisodeState>((ref) {
  return ActiveEpisodeNotifier(ref.watch(audioHandlerProvider), ref: ref);
});

// Navigation visibility changes only at thresholds, never on every pixel.
class ShellNavVisibilityNotifier extends StateNotifier<bool> {
  ShellNavVisibilityNotifier() : super(true);

  void setVisible(bool isVisible) {
    if (state != isVisible) {
      state = isVisible;
    }
  }
}

final shellNavVisibilityProvider =
    StateNotifierProvider<ShellNavVisibilityNotifier, bool>((ref) {
  return ShellNavVisibilityNotifier();
});

/// Index de l'onglet actif dans `AppShell` (0: Accueil, 1: Explorer, 2: Clips,
/// 3: Bibliothèque, 4: Profil). Permet notamment au lecteur Clips de se mettre
/// en pause dès que l'utilisateur quitte l'onglet et de recharger les non vus
/// à sa réouverture.
final activeShellTabIndexProvider = StateProvider<int>((ref) => 0);

final isFullPlayerOpenProvider = StateProvider<bool>((ref) => false);

/// ID de l'épisode dont le lecteur vidéo principal est actuellement affiché
/// en inline sur sa fiche (`EpisodeDetailsScreen`). Tant qu'il correspond à
/// l'épisode actif, le mini-lecteur vidéo flottant reste masqué pour éviter
/// toute double instanciation YouTube/vidéo et tout double audio.
final inlineVideoEpisodeIdProvider = StateProvider<String?>((ref) => null);

/// Only the main vertical page controls the shell. Reversing direction in the
/// middle of a page must never reopen the navigation.
bool handleShellScrollNotification(
    ScrollNotification notification, WidgetRef ref) {
  if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
    return false;
  }
  if (notification is! ScrollUpdateNotification &&
      notification is! UserScrollNotification) {
    return false;
  }
  final pixels = notification.metrics.pixels;
  final notifier = ref.read(shellNavVisibilityProvider.notifier);
  if (!ref.read(activeEpisodeProvider).hasActiveEpisode) {
    notifier.setVisible(true);
    return false;
  }
  if (notification is ScrollUpdateNotification) {
    if (pixels <= 24) {
      notifier.setVisible(true);
    } else if (pixels > 48 && (notification.scrollDelta ?? 0) > 0) {
      notifier.setVisible(false);
    }
  } else if (notification is UserScrollNotification) {
    if (pixels <= 24) {
      notifier.setVisible(true);
    } else if (pixels > 48 &&
        notification.direction == ScrollDirection.reverse) {
      notifier.setVisible(false);
    }
  }
  return false;
}
