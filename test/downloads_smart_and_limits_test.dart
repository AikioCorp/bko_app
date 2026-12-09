import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bko_app/core/theme/bko_theme.dart';
import 'package:bko_app/core/widgets/bko_download_toast.dart';
import 'package:bko_app/features/downloads/download_manager.dart';
import 'package:bko_app/features/downloads/widgets/download_limit_modal.dart';
import 'package:bko_app/features/settings/storage_settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SmartDownloadSettings Tests', () {
    test('1. Default settings match Smart Download spec (wifiOnly=true, autoDeletePlayed=true, episodesPerShow=2)', () {
      const settings = SmartDownloadSettings();
      expect(settings.enabled, isTrue);
      expect(settings.smartDownloadsEnabled, isTrue);
      expect(settings.wifiOnly, isTrue);
      expect(settings.autoDeletePlayed, isTrue);
      expect(settings.autoDeleteCompleted, isTrue);
      expect(settings.episodesPerShow, equals(2));
      expect(settings.autoDownloadNext, isTrue);
    });

    test('2. copyWith updates individual flags and clamps episodesPerShow to 1..3', () {
      const settings = SmartDownloadSettings();
      final updated = settings.copyWith(
        enabled: false,
        wifiOnly: false,
        episodesPerShow: 9,
      );
      expect(updated.enabled, isFalse);
      expect(updated.autoDeletePlayed, isTrue);
      expect(updated.wifiOnly, isFalse);
      expect(updated.episodesPerShow, equals(3));

      final clampedLow = settings.copyWith(episodesPerShow: 0);
      expect(clampedLow.episodesPerShow, equals(1));
    });

    test('3. JSON serialization and API payload roundtrip', () {
      const original = SmartDownloadSettings(
        enabled: true,
        wifiOnly: false,
        autoDeletePlayed: false,
        episodesPerShow: 3,
        autoDownloadNext: true,
      );
      final json = original.toJson();
      final restored = SmartDownloadSettings.fromJson(json);

      expect(restored, equals(original));
      expect(original.toApiJson(), equals({
        'enabled': true,
        'wifiOnly': false,
        'autoDeletePlayed': false,
        'episodesPerShow': 3,
      }));
    });
  });

  group('SmartDownloadSettingsNotifier Sync & Offline Fallback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('4. Syncs from GET /me/smart-downloads and sends PATCH /me/smart-downloads', () async {
      final calls = <String>[];
      Map<String, dynamic>? lastPatchBody;

      final notifier = SmartDownloadSettingsNotifier(
        autoLoad: false,
        tokenReader: () => 'test-token',
        apiGet: (path, {token, bypassCache = false}) async {
          calls.add('GET $path');
          return {
            'enabled': true,
            'wifiOnly': false,
            'autoDeletePlayed': true,
            'episodesPerShow': 3,
          };
        },
        apiPatch: (path, body, {token}) async {
          calls.add('PATCH $path');
          lastPatchBody = body;
          return body;
        },
      );

      await notifier.syncFromServer();
      expect(calls, contains('GET /me/smart-downloads'));
      expect(notifier.state.wifiOnly, isFalse);
      expect(notifier.state.episodesPerShow, equals(3));
      expect(notifier.isSyncedWithServer, isTrue);

      await notifier.updateSettings(episodesPerShow: 1, wifiOnly: true);
      expect(calls, contains('PATCH /me/smart-downloads'));
      expect(lastPatchBody, equals({
        'enabled': true,
        'wifiOnly': true,
        'autoDeletePlayed': true,
        'episodesPerShow': 1,
      }));
      expect(notifier.state.episodesPerShow, equals(1));
      expect(notifier.state.wifiOnly, isTrue);
    });

    test('5. Falls back to SharedPreferences when offline', () async {
      final notifier = SmartDownloadSettingsNotifier(
        autoLoad: false,
        tokenReader: () => 'test-token',
        apiGet: (path, {token, bypassCache = false}) async {
          throw Exception('Offline');
        },
        apiPatch: (path, body, {token}) async {
          throw Exception('Offline');
        },
      );

      await notifier.updateSettings(
        enabled: false,
        wifiOnly: false,
        autoDeletePlayed: false,
        episodesPerShow: 3,
      );

      // Recharger depuis SharedPreferences dans une nouvelle instance
      final restored = SmartDownloadSettingsNotifier(
        autoLoad: false,
        tokenReader: () => null,
      );
      await restored.loadFromLocal();

      expect(restored.state.enabled, isFalse);
      expect(restored.state.wifiOnly, isFalse);
      expect(restored.state.autoDeletePlayed, isFalse);
      expect(restored.state.episodesPerShow, equals(3));
    });
  });

  group('Remote Web→Phone Download Queue Sync', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('6. Downloads PENDING items from GET /me/download-queue and calls PATCH .../complete', () async {
      final completedPatches = <String>[];
      final downloadedIds = <String>[];

      final notifier = DownloadNotifier.forTest(
        isAuthenticatedReader: () => true,
        tokenReader: () => 'token-123',
        apiPost: (path, body, {token}) async => {'ok': true},
        apiGet: (path, {token, bypassCache = false}) async {
          if (path == '/me/download-queue') {
            return [
              {
                'episodeId': 'ep-pending-1',
                'status': 'PENDING',
                'episode': {
                  'id': 'ep-pending-1',
                  'title': 'Épisode depuis le Web',
                  'slug': 'ep-web-1',
                  'audioUrl': 'https://cdn.example.com/ep1.mp3',
                  'podcast': {
                    'id': 'pod-1',
                    'slug': 'pod-slug',
                    'name': 'Mon Podcast',
                  },
                },
              },
              {
                'episodeId': 'ep-already-done',
                'status': 'COMPLETED',
                'episode': {
                  'id': 'ep-already-done',
                  'title': 'Déjà complété',
                  'audioUrl': 'https://cdn.example.com/ep2.mp3',
                },
              },
            ];
          }
          return [];
        },
        apiPatch: (path, body, {token}) async {
          completedPatches.add(path);
          return {'ok': true};
        },
        downloadExecutor: (task) async {
          downloadedIds.add(task.episodeId);
          return task.copyWith(
            status: DownloadStatus.completed,
            progress: 1.0,
            localPath: '/mock/${task.episodeId}.mp3',
            fileSize: 4200000,
          );
        },
      );

      final count = await notifier.syncRemoteQueue();

      expect(count, equals(1));
      expect(downloadedIds, equals(['ep-pending-1']));
      expect(completedPatches, equals(['/me/download-queue/ep-pending-1/complete']));
      expect(notifier.isDownloaded('ep-pending-1'), isTrue);
      expect(notifier.isDownloaded('ep-already-done'), isFalse);
    });

    test('7. Does not mark remote queue item complete if download fails', () async {
      final completedPatches = <String>[];

      final notifier = DownloadNotifier.forTest(
        isAuthenticatedReader: () => true,
        tokenReader: () => 'token-123',
        apiPost: (path, body, {token}) async => {'ok': true},
        apiGet: (path, {token, bypassCache = false}) async {
          if (path == '/me/download-queue') {
            return {
              'items': [
                {
                  'episodeId': 'ep-fail-1',
                  'status': 'PENDING',
                  'episode': {
                    'id': 'ep-fail-1',
                    'title': 'Épisode en échec',
                    'audioUrl': 'https://cdn.example.com/fail.mp3',
                  },
                },
              ],
            };
          }
          return [];
        },
        apiPatch: (path, body, {token}) async {
          completedPatches.add(path);
          return {'ok': true};
        },
        downloadExecutor: (task) async {
          return task.copyWith(
            status: DownloadStatus.error,
            errorMessage: 'Erreur réseau simulée',
          );
        },
      );

      final count = await notifier.syncRemoteQueue();

      expect(count, equals(0));
      expect(completedPatches, isEmpty);
      expect(notifier.isDownloaded('ep-fail-1'), isFalse);
    });
  });

  group('Smart Download Execution Rules', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('8. Downloads N newest unplayed episodes per followed show and deletes played ones', () async {
      final downloadedIds = <String>[];
      const settings = SmartDownloadSettings(
        enabled: true,
        wifiOnly: true,
        autoDeletePlayed: true,
        episodesPerShow: 2,
      );

      final existingPlayedTask = DownloadTask(
        episodeId: 'ep-old-played',
        podcastSlug: 'show-1',
        episodeSlug: 'ep-old-played',
        title: 'Ancien épisode écouté',
        podcastName: 'Show 1',
        coverUrl: '',
        audioUrl: 'https://cdn.example.com/old.mp3',
        status: DownloadStatus.completed,
        progress: 1.0,
        localPath: null, // pas de fichier réel en test
        fileSize: 1000000,
        createdAt: DateTime(2026, 1, 1),
      );

      final notifier = DownloadNotifier.forTest(
        initialTasks: [existingPlayedTask],
        isAuthenticatedReader: () => true,
        tokenReader: () => 'token-123',
        smartSettingsReader: () => settings,
        isOnWifi: () async => true,
        apiGet: (path, {token, bypassCache = false}) async {
          if (path == '/me/history') {
            return [
              {'episodeId': 'ep-old-played', 'completed': true},
              {'episodeId': 'ep-played-recent', 'positionSeconds': 950, 'durationSeconds': 1000},
            ];
          }
          if (path == '/me/following') {
            return [
              {
                'podcast': {'id': 'p1', 'slug': 'show-1', 'name': 'Show 1'},
              },
            ];
          }
          if (path == '/podcasts/show-1') {
            return {
              'id': 'p1',
              'slug': 'show-1',
              'name': 'Show 1',
              'episodes': [
                {
                  'id': 'ep-played-recent',
                  'title': 'Déjà écouté',
                  'publishedAt': '2026-12-08T10:00:00Z',
                  'audioUrl': 'https://cdn.example.com/played.mp3',
                },
                {
                  'id': 'ep-new-3',
                  'title': 'Nouveau 3',
                  'publishedAt': '2026-12-07T10:00:00Z',
                  'audioUrl': 'https://cdn.example.com/new3.mp3',
                },
                {
                  'id': 'ep-new-2',
                  'title': 'Nouveau 2',
                  'publishedAt': '2026-12-06T10:00:00Z',
                  'audioUrl': 'https://cdn.example.com/new2.mp3',
                },
                {
                  'id': 'ep-new-1',
                  'title': 'Nouveau 1 (hors limite 2)',
                  'publishedAt': '2026-12-05T10:00:00Z',
                  'audioUrl': 'https://cdn.example.com/new1.mp3',
                },
              ],
            };
          }
          return [];
        },
        downloadExecutor: (task) async {
          downloadedIds.add(task.episodeId);
          return task.copyWith(
            status: DownloadStatus.completed,
            progress: 1.0,
            localPath: '/mock/${task.episodeId}.mp3',
            fileSize: 2000000,
          );
        },
      );

      final count = await notifier.runSmartDownloads();

      expect(count, equals(2));
      expect(downloadedIds, equals(['ep-new-3', 'ep-new-2']));
      expect(notifier.isDownloaded('ep-old-played'), isFalse);
      expect(notifier.isDownloaded('ep-new-3'), isTrue);
      expect(notifier.isDownloaded('ep-new-2'), isTrue);
      expect(notifier.isDownloaded('ep-new-1'), isFalse);
    });

    test('9. Respects wifiOnly: skips auto-download on cellular while still deleting played episodes', () async {
      final downloadedIds = <String>[];
      const settings = SmartDownloadSettings(
        enabled: true,
        wifiOnly: true,
        autoDeletePlayed: true,
        episodesPerShow: 2,
      );

      final existingPlayedTask = DownloadTask(
        episodeId: 'ep-finished',
        podcastSlug: 'show-1',
        episodeSlug: 'ep-finished',
        title: 'Épisode fini',
        podcastName: 'Show 1',
        coverUrl: '',
        audioUrl: 'https://cdn.example.com/finished.mp3',
        status: DownloadStatus.completed,
        progress: 1.0,
        createdAt: DateTime(2026, 1, 1),
      );

      final notifier = DownloadNotifier.forTest(
        initialTasks: [existingPlayedTask],
        isAuthenticatedReader: () => true,
        tokenReader: () => 'token-123',
        smartSettingsReader: () => settings,
        isOnWifi: () async => false, // Données mobiles uniquement
        apiGet: (path, {token, bypassCache = false}) async {
          if (path == '/me/history') {
            return [
              {'episodeId': 'ep-finished', 'completed': true},
            ];
          }
          if (path == '/me/following') {
            return [
              {'slug': 'show-1', 'name': 'Show 1'},
            ];
          }
          return [];
        },
        downloadExecutor: (task) async {
          downloadedIds.add(task.episodeId);
          return task.copyWith(status: DownloadStatus.completed, progress: 1.0);
        },
      );

      final count = await notifier.runSmartDownloads();

      expect(count, equals(0));
      expect(downloadedIds, isEmpty);
      expect(notifier.isDownloaded('ep-finished'), isFalse);
    });
  });

  group('Download Limits, Persistence and UI Tests', () {
    test('10. DownloadLimitException formats message correctly', () {
      const ex = DownloadLimitException('Limite atteinte : 1 épisode max sans compte');
      expect(ex.toString(), contains('1 épisode max'));
    });

    test('11. SharedPreferences correctly stores and restores download tasks', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final task = DownloadTask(
        episodeId: 'ep_guest_1',
        podcastSlug: 'podcast-test',
        episodeSlug: 'ep-1',
        title: 'Episode Invité 1',
        podcastName: 'Podcast Test',
        coverUrl: 'https://example.com/cover.jpg',
        audioUrl: 'https://example.com/audio.mp3',
        status: DownloadStatus.completed,
        progress: 1.0,
        localPath: '/mock/path/ep_guest_1.mp3',
        fileSize: 15000000,
        createdAt: DateTime.now(),
      );

      final taskJson = jsonEncode([task.toJson()]);
      await prefs.setString('bko_downloads_meta', taskJson);

      final retrieved = prefs.getString('bko_downloads_meta');
      expect(retrieved, isNotNull);

      final list = jsonDecode(retrieved!) as List;
      expect(list.length, equals(1));
      final decoded = DownloadTask.fromJson(list[0] as Map<String, dynamic>);
      expect(decoded.episodeId, equals('ep_guest_1'));
      expect(decoded.status, equals(DownloadStatus.completed));
      expect(decoded.fileSize, equals(15000000));
    });

    testWidgets('12. BkoDownloadToast renders sleek notification with episode title and action button', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  BkoDownloadToast.show(
                    context,
                    title: 'Épisode 42 - Innovation Digitale',
                    podcastName: 'Bamako Tech',
                  );
                },
                child: const Text('Lancer'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Lancer'));
      await tester.pump();

      expect(find.text('Téléchargement lancé'), findsOneWidget);
      expect(find.text('Épisode 42 - Innovation Digitale'), findsOneWidget);
      expect(find.text('Voir'), findsOneWidget);
    });

    testWidgets('13. DownloadLimitModal displays clear guest limit information and benefits', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DownloadLimitModal(),
          ),
        ),
      );

      expect(find.text('Téléchargements illimités'), findsOneWidget);
      expect(find.textContaining('épisode d\'essai hors-ligne'), findsOneWidget);
      expect(find.text('Écoute hors-ligne illimitée'), findsOneWidget);
      expect(find.text('Synchronisation automatique'), findsOneWidget);
      expect(find.text('Se connecter ou créer un compte'), findsOneWidget);
      expect(find.text('Gérer mes téléchargements'), findsOneWidget);
    });

    testWidgets('14. StorageSettingsScreen renders Téléchargement intelligent section and updates episodesPerShow', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final smartNotifier = SmartDownloadSettingsNotifier(
        autoLoad: false,
        tokenReader: () => null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            smartDownloadSettingsProvider.overrideWith((_) => smartNotifier),
            downloadProvider.overrideWith((_) => DownloadNotifier.forTest()),
          ],
          child: MaterialApp(
            theme: BkoTheme.darkTheme,
            home: const StorageSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TÉLÉCHARGEMENT INTELLIGENT'), findsOneWidget);
      expect(find.text('Activer le téléchargement intelligent'), findsOneWidget);
      expect(find.text('Wi-Fi uniquement'), findsOneWidget);
      expect(find.text('Supprimer les épisodes déjà écoutés'), findsOneWidget);
      expect(find.text('1 épisode'), findsOneWidget);
      expect(find.text('2 épisodes'), findsOneWidget);
      expect(find.text('3 épisodes'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('3 épisodes'), 100);
      await tester.tap(find.text('3 épisodes'));
      await tester.pumpAndSettle();

      expect(smartNotifier.state.episodesPerShow, equals(3));
    });
  });
}
