import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/bko_api.dart';
import '../auth/auth_controller.dart';

/// Paramètres du Téléchargement intelligent (Smart Download),
/// synchronisés avec `/me/smart-downloads` et mis en cache localement via SharedPreferences.
class SmartDownloadSettings {
  static const int minEpisodesPerShow = 1;
  static const int maxEpisodesPerShow = 3;

  final bool enabled;
  final bool wifiOnly;
  final bool autoDeletePlayed;
  final int episodesPerShow;
  final bool autoDownloadNext;

  const SmartDownloadSettings({
    this.enabled = true,
    this.wifiOnly = true,
    this.autoDeletePlayed = true,
    this.episodesPerShow = 2,
    this.autoDownloadNext = true,
  });

  /// Alias de compatibilité avec le code existant.
  bool get smartDownloadsEnabled => enabled;

  /// Alias de compatibilité avec le code existant.
  bool get autoDeleteCompleted => autoDeletePlayed;

  static int clampEpisodesPerShow(int value) {
    if (value < minEpisodesPerShow) return minEpisodesPerShow;
    if (value > maxEpisodesPerShow) return maxEpisodesPerShow;
    return value;
  }

  SmartDownloadSettings copyWith({
    bool? enabled,
    bool? smartDownloadsEnabled,
    bool? wifiOnly,
    bool? autoDeletePlayed,
    bool? autoDeleteCompleted,
    int? episodesPerShow,
    bool? autoDownloadNext,
  }) {
    return SmartDownloadSettings(
      enabled: enabled ?? smartDownloadsEnabled ?? this.enabled,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      autoDeletePlayed:
          autoDeletePlayed ?? autoDeleteCompleted ?? this.autoDeletePlayed,
      episodesPerShow: episodesPerShow != null
          ? clampEpisodesPerShow(episodesPerShow)
          : this.episodesPerShow,
      autoDownloadNext: autoDownloadNext ?? this.autoDownloadNext,
    );
  }

  /// Format envoyé à l'API `PATCH /me/smart-downloads`.
  Map<String, dynamic> toApiJson() => {
        'enabled': enabled,
        'wifiOnly': wifiOnly,
        'autoDeletePlayed': autoDeletePlayed,
        'episodesPerShow': episodesPerShow,
      };

  /// Format complet persisté localement dans SharedPreferences.
  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'smartDownloadsEnabled': enabled,
        'wifiOnly': wifiOnly,
        'autoDeletePlayed': autoDeletePlayed,
        'autoDeleteCompleted': autoDeletePlayed,
        'episodesPerShow': episodesPerShow,
        'autoDownloadNext': autoDownloadNext,
      };

  factory SmartDownloadSettings.fromJson(Map<String, dynamic> json) {
    final rawEnabled = json['enabled'] ?? json['smartDownloadsEnabled'];
    final rawWifiOnly = json['wifiOnly'] ?? json['wifi_only'];
    final rawAutoDelete = json['autoDeletePlayed'] ??
        json['autoDeleteCompleted'] ??
        json['auto_delete_played'];
    final rawEpisodesPerShow = json['episodesPerShow'] ??
        json['maxEpisodesPerShow'] ??
        json['episodes_per_show'];
    final rawAutoNext = json['autoDownloadNext'];

    int parsedCount = 2;
    if (rawEpisodesPerShow is int) {
      parsedCount = clampEpisodesPerShow(rawEpisodesPerShow);
    } else if (rawEpisodesPerShow is num) {
      parsedCount = clampEpisodesPerShow(rawEpisodesPerShow.toInt());
    } else if (rawEpisodesPerShow is String) {
      final parsed = int.tryParse(rawEpisodesPerShow);
      if (parsed != null) parsedCount = clampEpisodesPerShow(parsed);
    }

    return SmartDownloadSettings(
      enabled: rawEnabled is bool ? rawEnabled : true,
      wifiOnly: rawWifiOnly is bool ? rawWifiOnly : true,
      autoDeletePlayed: rawAutoDelete is bool ? rawAutoDelete : true,
      episodesPerShow: parsedCount,
      autoDownloadNext: rawAutoNext is bool ? rawAutoNext : true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SmartDownloadSettings &&
        other.enabled == enabled &&
        other.wifiOnly == wifiOnly &&
        other.autoDeletePlayed == autoDeletePlayed &&
        other.episodesPerShow == episodesPerShow &&
        other.autoDownloadNext == autoDownloadNext;
  }

  @override
  int get hashCode => Object.hash(
        enabled,
        wifiOnly,
        autoDeletePlayed,
        episodesPerShow,
        autoDownloadNext,
      );
}

typedef SmartSettingsApiGet = Future<dynamic> Function(
  String path, {
  String? token,
  bool bypassCache,
});

typedef SmartSettingsApiPatch = Future<dynamic> Function(
  String path,
  Map<String, dynamic> body, {
  String? token,
});

/// Détection légère de la connexion Wi-Fi sans plugin natif supplémentaire.
Future<bool> defaultCheckIsOnWifi() async {
  if (kIsWeb) return true;
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.any,
    );
    if (interfaces.isEmpty) return false;

    bool hasWifi = false;
    bool hasCellular = false;
    for (final iface in interfaces) {
      final name = iface.name.toLowerCase();
      if (name.startsWith('wlan') ||
          name.startsWith('wifi') ||
          name.contains('wi-fi') ||
          name == 'en0' ||
          name.startsWith('eth')) {
        hasWifi = true;
      } else if (name.startsWith('rmnet') ||
          name.startsWith('ccmni') ||
          name.startsWith('pdp_ip') ||
          name.contains('cellular') ||
          name.startsWith('wwan')) {
        hasCellular = true;
      }
    }

    if (hasWifi) return true;
    if (hasCellular) return false;
    // Sur certains environnements (simulateur / desktop), on ne bloque pas.
    return true;
  } catch (_) {
    return true;
  }
}

/// Gère l'état des paramètres Smart Download, leur persistance locale
/// (`SharedPreferences`) et leur synchronisation avec `GET/PATCH /me/smart-downloads`.
class SmartDownloadSettingsNotifier extends StateNotifier<SmartDownloadSettings> {
  static const storageKey = 'bko_smart_downloads_settings_v1';

  final Ref? _ref;
  final SmartSettingsApiGet _apiGet;
  final SmartSettingsApiPatch _apiPatch;
  final String? Function()? _tokenReader;

  bool _isSyncing = false;
  bool _syncedWithServer = false;

  SmartDownloadSettingsNotifier({
    Ref? ref,
    SmartSettingsApiGet? apiGet,
    SmartSettingsApiPatch? apiPatch,
    String? Function()? tokenReader,
    bool autoLoad = true,
  })  : _ref = ref,
        _apiGet = apiGet ?? BkoApi.get,
        _apiPatch = apiPatch ?? BkoApi.patch,
        _tokenReader = tokenReader,
        super(const SmartDownloadSettings()) {
    if (autoLoad) {
      Future.microtask(initialize);
    }
  }

  bool get isSyncedWithServer => _syncedWithServer;

  String? _readToken() {
    if (_tokenReader != null) return _tokenReader!();
    if (!mounted) return null;
    final auth = _ref?.read(authProvider);
    if (auth == null || !auth.isAuthenticated) return null;
    return auth.token;
  }

  Future<void> initialize() async {
    await loadFromLocal();
    if (!mounted) return;
    await syncFromServer();
  }

  Future<void> loadFromLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (!mounted) return;
        if (decoded is Map<String, dynamic>) {
          state = SmartDownloadSettings.fromJson(decoded);
        } else if (decoded is Map) {
          state = SmartDownloadSettings.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _saveToLocal(SmartDownloadSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  /// Charge les réglages depuis `GET /me/smart-downloads` si l'utilisateur est connecté.
  /// En cas d'erreur réseau ou hors-ligne, conserve le fallback local.
  Future<void> syncFromServer() async {
    if (_isSyncing) return;
    final token = _readToken();
    if (token == null || token.isEmpty) return;

    _isSyncing = true;
    try {
      final res = await _apiGet(
        '/me/smart-downloads',
        token: token,
        bypassCache: true,
      );
      final map = _extractSettingsMap(res);
      if (map != null) {
        final remote = SmartDownloadSettings.fromJson(map).copyWith(
          autoDownloadNext: state.autoDownloadNext,
        );
        state = remote;
        _syncedWithServer = true;
        await _saveToLocal(remote);
      }
    } catch (e) {
      debugPrint('[SmartDownloads] Fallback local (GET /me/smart-downloads): $e');
    } finally {
      _isSyncing = false;
    }
  }

  /// Met à jour les réglages localement immédiatement, puis synchronise via
  /// `PATCH /me/smart-downloads` si connecté (avec fallback local silencieux hors-ligne).
  Future<void> updateSettings({
    bool? enabled,
    bool? smartDownloadsEnabled,
    bool? wifiOnly,
    bool? autoDeletePlayed,
    bool? autoDeleteCompleted,
    int? episodesPerShow,
    bool? autoDownloadNext,
  }) async {
    final next = state.copyWith(
      enabled: enabled ?? smartDownloadsEnabled,
      wifiOnly: wifiOnly,
      autoDeletePlayed: autoDeletePlayed ?? autoDeleteCompleted,
      episodesPerShow: episodesPerShow,
      autoDownloadNext: autoDownloadNext,
    );

    state = next;
    await _saveToLocal(next);

    final token = _readToken();
    if (token == null || token.isEmpty) return;

    try {
      final res = await _apiPatch(
        '/me/smart-downloads',
        next.toApiJson(),
        token: token,
      );
      final map = _extractSettingsMap(res);
      if (map != null) {
        final confirmed = SmartDownloadSettings.fromJson(map).copyWith(
          autoDownloadNext: next.autoDownloadNext,
        );
        state = confirmed;
        await _saveToLocal(confirmed);
      }
      _syncedWithServer = true;
    } catch (e) {
      debugPrint('[SmartDownloads] Sauvegarde locale conservée (PATCH /me/smart-downloads): $e');
    }
  }

  Map<String, dynamic>? _extractSettingsMap(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      if (raw['settings'] is Map) {
        return Map<String, dynamic>.from(raw['settings'] as Map);
      }
      if (raw['smartDownloads'] is Map) {
        return Map<String, dynamic>.from(raw['smartDownloads'] as Map);
      }
      return raw;
    }
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      if (m['settings'] is Map) {
        return Map<String, dynamic>.from(m['settings'] as Map);
      }
      if (m['smartDownloads'] is Map) {
        return Map<String, dynamic>.from(m['smartDownloads'] as Map);
      }
      return m;
    }
    return null;
  }
}

final smartDownloadSettingsProvider = StateNotifierProvider<
    SmartDownloadSettingsNotifier, SmartDownloadSettings>((ref) {
  return SmartDownloadSettingsNotifier(ref: ref);
});
