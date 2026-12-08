import 'analytics/bko_posthog.dart';
import 'network/bko_api.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final localDiscoveryProvider = ChangeNotifierProvider<LocalDiscovery>((ref) {
  final service = LocalDiscovery();
  unawaited(service.ready);
  return service;
});

/// Anonymous interests stay on this device. No account or network is required.
class LocalDiscovery extends ChangeNotifier {
  static const storageKey = 'local_discovery_v1';
  late final Future<void> ready = _load();
  SharedPreferences? _prefs;
  Future<void> _writes = Future.value();
  bool _disposed = false;
  bool loaded = false;
  bool dismissed = false;
  final Set<String> interests = {};
  final Set<String> hidden = {};
  final List<Map<String, dynamic>> recent = [];
  final Set<String> _mergedKeys = {};
  Map<String, dynamic>? lastListened;

  /// Thèmes effectifs pour la personnalisation invité :
  /// combine les intérêts explicitement choisis et les thèmes issus des écoutes locales.
  List<String> get effectiveTopics {
    final result = <String>[];
    final seen = <String>{};
    void addToken(String raw) {
      final token = normalize(raw);
      if (token.isEmpty || hidden.contains('topic:$token')) return;
      if (seen.add(token)) result.add(token);
    }

    for (final interest in interests) {
      addToken(interest);
    }
    for (final entry in recent) {
      for (final topic in topics(entry)) {
        addToken(topic);
      }
      if (result.length >= 20) break;
    }
    return result.take(20).toList();
  }

  /// Identifiants d'épisodes récemment écoutés localement.
  List<String> get recentEpisodeIds {
    final seen = <String>{};
    final ids = <String>[];
    for (final entry in recent) {
      final id = '${entry['id'] ?? ''}'.trim();
      if (id.isNotEmpty && !id.startsWith('podcast:') && seen.add(id)) {
        ids.add(id);
        if (ids.length >= 100) break;
      }
    }
    return ids;
  }

  /// Identifiants d'émissions écoutées ou consultées localement.
  List<String> get recentPodcastIds {
    final seen = <String>{};
    final ids = <String>[];
    for (final entry in recent) {
      final podcast = entry['podcast'];
      String? pid;
      if (podcast is Map) {
        final rawId = '${podcast['id'] ?? ''}'.trim();
        if (rawId.isNotEmpty) pid = rawId;
      }
      if (pid == null) {
        final raw = '${entry['id'] ?? ''}'.trim();
        if (raw.startsWith('podcast:')) {
          final stripped = raw.substring('podcast:'.length).trim();
          if (stripped.isNotEmpty) pid = stripped;
        }
      }
      if (pid != null && seen.add(pid)) {
        ids.add(pid);
        if (ids.length >= 20) break;
      }
    }
    return ids;
  }

  /// Identifiants d'épisodes marqués « Pas intéressé » localement.
  List<String> get hiddenEpisodeIds {
    final seen = <String>{};
    final ids = <String>[];
    for (final token in hidden) {
      if (token.startsWith('episode:')) {
        final id = token.substring('episode:'.length).trim();
        if (id.isNotEmpty && seen.add(id)) {
          ids.add(id);
          if (ids.length >= 100) break;
        }
      }
    }
    return ids;
  }

  /// Indique si l'invité dispose déjà de signaux locaux (thèmes, écoutes ou masquages).
  bool get hasLocalSignals =>
      interests.isNotEmpty || recent.isNotEmpty || hidden.isNotEmpty;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static Map<String, dynamic> episode(Map item) => Map<String, dynamic>.from(
      item['episode'] is Map ? item['episode'] as Map : item);

  static String normalize(dynamic value) =>
      '${value ?? ''}'.trim().toLowerCase();

  static Set<String> topics(Map item) {
    final ep = episode(item);
    final podcast = ep['podcast'] is Map ? ep['podcast'] as Map : {};
    final result = <String>{};
    for (final source in [ep, podcast]) {
      for (final key in [
        'category',
        'categoryId',
        'categories',
        'topics',
        'tags'
      ]) {
        final value = source[key];
        for (final entry in value is List ? value : [value]) {
          if (entry is Map) {
            final nested = entry['topic'] ?? entry['category'];
            if (nested is Map) {
              result.addAll(['id', 'slug', 'name']
                  .map((key) => normalize(nested[key]))
                  .where((s) => s.isNotEmpty));
            }
            for (final field in ['id', 'slug', 'name']) {
              final token = normalize(entry[field]);
              if (token.isNotEmpty) result.add(token);
            }
          } else if (entry is String && entry.trim().isNotEmpty) {
            result.add(normalize(entry));
          }
        }
      }
    }
    return result;
  }

  static Set<String> shows(Map item) {
    final ep = episode(item);
    final p = ep['podcast'] is Map ? ep['podcast'] as Map : {};
    return [p['id'], p['slug'], p['name'], ep['showName']]
        .map(normalize)
        .where((v) => v.isNotEmpty)
        .map((v) => 'show:$v')
        .toSet();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = _prefs!.getString(storageKey);
      if (raw != null) {
        final data = jsonDecode(raw) as Map;
        dismissed = data['dismissed'] == true;
        interests
            .addAll((data['interests'] as List? ?? []).whereType<String>());
        hidden.addAll((data['hidden'] as List? ?? []).whereType<String>());
        _mergedKeys
            .addAll((data['mergedKeys'] as List? ?? []).whereType<String>());
        recent.addAll((data['recent'] as List? ?? [])
            .whereType<Map>()
            .take(40)
            .map((e) => Map<String, dynamic>.from(e)));
        if (data['lastListened'] is Map) {
          lastListened = Map<String, dynamic>.from(data['lastListened']);
        }
      }
    } catch (_) {
      // An unavailable or old local cache must never block discovery.
    }
    loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> _save() async {
    if (!_disposed) notifyListeners();
    final snapshot = jsonEncode({
      'dismissed': dismissed,
      'interests': interests.toList(),
      'hidden': hidden.toList(),
      'mergedKeys': _mergedKeys.toList(),
      'recent': recent,
      'lastListened': lastListened,
    });
    _writes = _writes.then((_) async {
      try {
        await _prefs?.setString(storageKey, snapshot);
      } catch (_) {}
    });
    await _writes;
  }

  Future<void> choose(Iterable<String> tokens, {String? topic}) async {
    await ready;
    final selected = tokens.map(normalize).where((s) => s.isNotEmpty).toSet();
    final added = selected.difference(interests);
    for (final topic in topic != null && added.isNotEmpty ? [topic] : added) {
      unawaited(
          BkoPosthog.capture('topic_selected', properties: {'topic': topic}));
    }
    interests.addAll(selected);
    dismissed = true;
    await _save();
  }

  Future<void> dismiss() async {
    await ready;
    dismissed = true;
    await _save();
  }

  Future<void> record(Map item, {bool listened = false}) async {
    await ready;
    final ep = episode(item);
    final id = '${ep['id'] ?? ''}';
    if (id.isEmpty) return;
    final previous = recent.where((e) => e['id'] == id).firstOrNull;
    // Keep only recommendation metadata, never URLs or account fields.
    final p = ep['podcast'] is Map ? ep['podcast'] as Map : {};
    final entry = <String, dynamic>{
      'id': id,
      'podcast': {
        for (final key in ['id', 'slug', 'name'])
          if (p[key] != null && '${p[key]}'.isNotEmpty) key: p[key]
      },
      'topics': {...topics(previous ?? {}), ...topics(ep)}.toList(),
    };
    if (previous?['podcast'] is Map) {
      entry['podcast'] = {
        ...previous!['podcast'] as Map,
        ...entry['podcast'] as Map
      };
    }
    recent.removeWhere((e) => e['id'] == id);
    recent.insert(0, entry);
    if (recent.length > 40) recent.removeLast();
    if (listened) lastListened = entry;
    await _save();
  }

  bool allows(Map item) {
    final ep = episode(item);
    return !hidden.contains('episode:${ep['id']}') &&
        shows(ep).intersection(hidden).isEmpty;
  }

  Future<void> lessLike(Map item) async {
    await ready;
    final ep = episode(item);
    if (ep['id'] != null) {
      hidden.add('episode:${ep['id']}');
      unawaited(BkoPosthog.capture('less_like_this',
          properties: {'episodeId': '${ep['id']}'}));
    }
    hidden.addAll(shows(ep));
    hidden.addAll(topics(ep).map((t) => 'topic:$t'));
    await _save();
  }

  /// Annule un masquage local « Moins de contenus comme ça ».
  Future<void> unhide(Map item) async {
    await ready;
    final ep = episode(item);
    if (ep['id'] != null) {
      hidden.remove('episode:${ep['id']}');
    }
    hidden.removeAll(shows(ep));
    hidden.removeAll(topics(ep).map((t) => 'topic:$t'));
    await _save();
  }

  /// Fusionne les signaux d'écoute et de masquage de l'invité vers le compte
  /// nouvellement connecté (idempotent par utilisateur, sans écraser les préférences serveur).
  Future<void> mergeToAccount({
    required String token,
    required String userId,
  }) async {
    await ready;
    if (token.isEmpty || userId.isEmpty) return;

    final pendingEpisodes = recentEpisodeIds
        .where((id) => !_mergedKeys.contains('$userId:ep:$id'))
        .take(25)
        .toList();
    final pendingHidden = hiddenEpisodeIds
        .where((id) => !_mergedKeys.contains('$userId:hide:$id'))
        .take(25)
        .toList();

    if (pendingEpisodes.isEmpty && pendingHidden.isEmpty) return;

    var changed = false;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    if (pendingEpisodes.isNotEmpty) {
      try {
        await BkoApi.post(
          '/recommendations/events/listening',
          {
            'events': [
              for (final epId in pendingEpisodes)
                {
                  'clientEventId': 'guest-merge-$userId-$epId',
                  'sessionId': 'guest-merge-$userId',
                  'episodeId': epId,
                  'eventType': 'complete',
                  'positionSeconds': 60,
                  'deltaSeconds': 60,
                  'occurredAtClient': nowIso,
                  'playSource': 'guest_merge',
                },
            ],
          },
          token: token,
        );
        for (final epId in pendingEpisodes) {
          _mergedKeys.add('$userId:ep:$epId');
        }
        changed = true;
      } catch (_) {
        // Ne jamais bloquer la connexion si la fusion réseau échoue.
      }
    }

    for (final epId in pendingHidden) {
      try {
        await BkoApi.post(
          '/recommendations/feedback',
          {
            'targetType': 'EPISODE',
            'targetId': epId,
            'action': 'NOT_INTERESTED',
          },
          token: token,
        );
        _mergedKeys.add('$userId:hide:$epId');
        changed = true;
      } catch (_) {}
    }

    if (changed) {
      await _save();
    }
  }

  int score(Map item) {
    final tags = topics(item);
    final show = shows(item);
    var value = tags.intersection(interests).length * 12;
    for (var i = 0; i < recent.length; i++) {
      final weight = i < 5 ? 4 : 1;
      value += tags.intersection(topics(recent[i])).length * weight;
      if (show.intersection(shows(recent[i])).isNotEmpty) value += weight * 3;
    }
    value -= tags.where((t) => hidden.contains('topic:$t')).length * 100;
    return value;
  }

  List<Map<String, dynamic>> rank(Iterable<dynamic> items) {
    final seen = <String>{};
    final indexed = <({int index, Map<String, dynamic> item})>[];
    for (final raw in items.whereType<Map>()) {
      final ep = episode(raw);
      final id = '${ep['id'] ?? ''}';
      if (ep['title'] == null ||
          !allows(ep) ||
          (id.isNotEmpty && !seen.add(id))) {
        continue;
      }
      indexed
          .add((index: indexed.length, item: Map<String, dynamic>.from(raw)));
    }
    indexed.sort((a, b) {
      final difference = score(b.item).compareTo(score(a.item));
      return difference == 0 ? a.index.compareTo(b.index) : difference;
    });
    return indexed.map((e) => e.item).toList();
  }

  List<Map<String, dynamic>> because(Iterable<dynamic> items, Map seed) =>
      rank(items)
          .where((item) => episode(item)['id'] != seed['id'])
          .where((item) =>
              shows(item).intersection(shows(seed)).isNotEmpty ||
              topics(item).intersection(topics(seed)).isNotEmpty)
          .take(10)
          .toList();
}
