import 'dart:convert';
import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/home/recommendation_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recommendations send stored interests, recent IDs and auth token',
      () async {
    SharedPreferences.setMockInitialValues({
      LocalDiscovery.storageKey: jsonEncode({
        'interests': ['culture', 'sciences & société'],
        'recent': [
          {'id': 'ep1'},
          {'id': 'podcast:show1'},
        ],
      }),
    });
    final local = LocalDiscovery();
    await local.ready;
    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response(requestOptions: options, data: {
        'success': true,
        'data': {
          'items': [
            {'id': 'ep2', 'title': 'Suggestion'},
            {'id': 'ep2', 'title': 'Doublon'},
            {'title': 'Sans identifiant'},
          ],
        },
      }));
    });
    BkoApi.dio.interceptors.add(interceptor);
    addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));
    final container = ProviderContainer(overrides: [
      localDiscoveryProvider.overrideWith((ref) => local),
      authProvider.overrideWith((ref) => AuthNotifier.withInitialState(
          const AuthState(isAuthenticated: true, token: 'test-token'))),
    ]);
    addTearDown(container.dispose);
    final items = await container.read(forYouRecommendationsProvider.future);
    await container.read(trendingRecommendationsProvider.future);
    expect(items.single['id'], 'ep2');
    final uri = Uri.parse(requests.first.path);
    expect(uri.path, endsWith('/recommendations/for-you'));
    expect(uri.queryParameters['topics'], 'culture,sciences & société');
    expect(uri.queryParameters['recentEpisodeIds'], 'ep1');
    expect(uri.queryParameters['limit'], '12');
    expect(requests.first.headers['Authorization'], 'Bearer test-token');
    expect(requests.last.path, endsWith('/recommendations/trending?limit=12'));
    expect(
        LocalDiscovery.topics({
          'topics': [
            {
              'topic': {'slug': 'culture'}
            }
          ]
        }),
        contains('culture'));
  });

  for (final failure in ['offline', 'empty', 'malformed']) {
    test('$failure leaves recommendations available for local fallback',
        () async {
      final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
        if (failure == 'offline') {
          handler.reject(DioException(
              requestOptions: options, type: DioExceptionType.connectionError));
        } else {
          handler.resolve(Response(requestOptions: options, data: {
            'success': true,
            'data': {'items': failure == 'empty' ? [] : 'invalid'},
          }));
        }
      });
      BkoApi.dio.interceptors.add(interceptor);
      addTearDown(() => BkoApi.dio.interceptors.remove(interceptor));
      final container = ProviderContainer(overrides: [
        authProvider.overrideWith(
            (ref) => AuthNotifier.withInitialState(const AuthState())),
      ]);
      addTearDown(container.dispose);
      expect(await container.read(trendingRecommendationsProvider.future),
          isEmpty);
    });
  }
}
