import 'package:bko_app/core/analytics/bko_posthog.dart';
import 'package:bko_app/core/local_discovery.dart';
import 'package:bko_app/core/network/bko_api.dart';
import 'package:bko_app/features/auth/auth_controller.dart';
import 'package:bko_app/features/shell/shell_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posthog_flutter/src/posthog_flutter_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'video_playback_harmony_test.dart' show FakeBkoAudioHandler;

class RecordingPosthog extends PosthogFlutterPlatformInterface {
  final calls = <({String name, Map<String, Object>? properties})>[];
  Object? failure;

  Future<void> record(String name, [Map<String, Object>? properties]) async {
    if (failure != null) throw failure!;
    calls.add((name: name, properties: properties));
  }

  @override
  Future<void> capture(
          {required String eventName, Map<String, Object>? properties}) =>
      record(eventName, properties);

  @override
  Future<void> screen(
          {required String screenName, Map<String, Object>? properties}) =>
      record(screenName, properties);

  @override
  Future<void> identify(
          {required String userId,
          Map<String, Object>? userProperties,
          Map<String, Object>? userPropertiesSetOnce}) =>
      record('identify', {'userId': userId});

  @override
  Future<void> reset() => record('reset');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = PosthogFlutterPlatformInterface.instance;
  late RecordingPosthog sdk;
  setUp(() {
    sdk = RecordingPosthog();
    PosthogFlutterPlatformInterface.instance = sdk;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() => PosthogFlutterPlatformInterface.instance = original);

  test('analytics failures never escape, including absent native plugin',
      () async {
    for (final error in [MissingPluginException(), StateError('offline')]) {
      sdk.failure = error;
      await BkoPosthog.capture('episode_played');
      await BkoPosthog.screen('home');
      await BkoPosthog.identify('user-1');
      await BkoPosthog.reset();
    }
    expect(sdk.calls, isEmpty);
  });

  test('identify uses only a stable ID and reset follows it', () async {
    await BkoPosthog.identify(null);
    await BkoPosthog.identify('');
    await BkoPosthog.identify('user-1');
    await BkoPosthog.reset();
    expect(sdk.calls.map((call) => call.name), ['identify', 'reset']);
    expect(sdk.calls.first.properties, {'userId': 'user-1'});
  });

  for (final otp in [false, true]) {
    test(
        'successful ${otp ? 'OTP' : 'password'} auth identifies then logout resets',
        () async {
      final stub = InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response<dynamic>(requestOptions: request, data: {
          'success': true,
          'data': {
            'accessToken': 'test-token',
            'user': {'id': 'user-1'}
          },
        }));
      });
      BkoApi.dio.interceptors.add(stub);
      addTearDown(() => BkoApi.dio.interceptors.remove(stub));
      final auth = AuthNotifier.withInitialState(const AuthState());
      addTearDown(auth.dispose);
      if (otp) {
        expect(
            (await auth.verifyOtpLogin(identifier: 'test', otpCode: '000000'))
                .ok,
            isTrue);
      } else {
        expect((await auth.login('test', 'test-password')).ok, isTrue);
      }
      expect(sdk.calls.single.name, 'identify');
      expect(sdk.calls.single.properties, {'userId': 'user-1'});
      await auth.logout();
      expect(sdk.calls.last.name, 'reset');
      expect(auth.state.isAuthenticated, isFalse);
    });
  }

  test('one topic selection and less-like action retain their event contract',
      () async {
    final local = LocalDiscovery();
    await local.choose(['category-id', 'culture', 'Culture'], topic: 'culture');
    await local.choose(['category-id', 'culture', 'Culture'], topic: 'culture');
    await local.lessLike({'id': 'episode-1'});
    await Future<void>.delayed(Duration.zero);
    expect(sdk.calls.map((call) => call.name),
        ['topic_selected', 'less_like_this']);
    expect(sdk.calls[0].properties, containsPair('topic', 'culture'));
    expect(sdk.calls[1].properties, containsPair('episodeId', 'episode-1'));
    local.dispose();
  });

  test('play event includes actual podcast ID and excludes invalid media',
      () async {
    final handler = FakeBkoAudioHandler();
    final player = ActiveEpisodeNotifier(handler);
    final ok = await player.playEpisode(
      title: 'Episode',
      showName: 'Podcast',
      duration: '4 min',
      coverUrl: '',
      episodeId: 'episode-1',
      podcastId: 'podcast-1',
      audioUrl: 'https://example.com/audio.mp3',
    );
    expect(ok, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(sdk.calls.single.name, 'episode_played');
    expect(
        sdk.calls.single.properties,
        allOf(
          containsPair('episodeId', 'episode-1'),
          containsPair('podcastId', 'podcast-1'),
          containsPair('mode', 'AUDIO'),
        ));
    expect(
        await player.playEpisode(
            title: 'Unavailable', showName: '', duration: '', coverUrl: ''),
        isFalse);
    expect(sdk.calls, hasLength(1));
    player.dispose();
    handler.dispose();
  });
}
