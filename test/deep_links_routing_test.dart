import 'dart:io';

import 'package:bko_app/core/routing/app_router.dart';
import 'package:bko_app/core/routing/deep_link_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BkoDeepLinks share URL builders', () {
    test('generates canonical bamakopodcast.studio URLs for podcasts and episodes', () {
      expect(
        BkoDeepLinks.podcastShareUrl('voix-de-bamako'),
        'https://bamakopodcast.studio/podcasts/voix-de-bamako',
      );
      expect(
        BkoDeepLinks.episodeShareUrl(
          podcastSlug: 'voix-de-bamako',
          episodeSlug: 'episode-1',
        ),
        'https://bamakopodcast.studio/podcasts/voix-de-bamako/episodes/episode-1',
      );
      expect(
        BkoDeepLinks.episodeShareUrl(
          podcastSlug: '',
          episodeSlug: 'episode-1',
        ),
        'https://bamakopodcast.studio/episodes/episode-1',
      );
    });
  });

  group('BkoDeepLinks.resolveInternalRoute', () {
    test('resolves HTTPS App Links and Universal Links for bamakopodcast.studio', () {
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/podcasts/mon-show'),
        ),
        '/podcasts/mon-show',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://www.bamakopodcast.studio/podcasts/mon-show/'),
        ),
        '/podcasts/mon-show',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/podcasts/mon-show/episodes/ep-1'),
        ),
        '/podcasts/mon-show/episodes/ep-1',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/podcasts/mon-show/episodes/ep-1?t=95'),
        ),
        '/podcasts/mon-show/episodes/ep-1?t=95',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/episodes/ep-solo'),
        ),
        '/episodes/ep-solo',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/explore?q=tech'),
        ),
        '/explore?q=tech',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/categories/culture'),
        ),
        '/explore/category/culture',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/categories'),
        ),
        '/explore',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/app'),
        ),
        '/',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/app/podcasts/mon-show'),
        ),
        '/podcasts/mon-show',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('https://bamakopodcast.studio/app?to=/podcasts/mon-show/episodes/ep-1'),
        ),
        '/podcasts/mon-show/episodes/ep-1',
      );
    });

    test('resolves custom schemes bamakopodcast:// and bko://', () {
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('bamakopodcast://podcasts/mon-show'),
        ),
        '/podcasts/mon-show',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('bamakopodcast://podcasts/mon-show/episodes/ep-1'),
        ),
        '/podcasts/mon-show/episodes/ep-1',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('bamakopodcast://episodes/ep-solo'),
        ),
        '/episodes/ep-solo',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('bamakopodcast://categories/musique'),
        ),
        '/explore/category/musique',
      );
      expect(
        BkoDeepLinks.resolveInternalRoute(
          Uri.parse('bko://podcast/mon-show'),
        ),
        '/podcasts/mon-show',
      );
    });
  });

  group('BkoDeepLinks.resolveGoRouterRedirect', () {
    test('returns null for already canonical internal routes to avoid loops', () {
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/podcasts/mon-show')),
        isNull,
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(
          Uri.parse('/podcasts/mon-show/episodes/ep-1'),
        ),
        isNull,
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/episodes/ep-1')),
        isNull,
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/explore?q=bamako')),
        isNull,
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/splash')),
        isNull,
      );
    });

    test('redirects external URIs, trailing slashes and web aliases', () {
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(
          Uri.parse('https://bamakopodcast.studio/podcasts/mon-show/episodes/ep-1'),
        ),
        '/podcasts/mon-show/episodes/ep-1',
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/podcasts/mon-show/')),
        '/podcasts/mon-show',
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/categories/culture')),
        '/explore/category/culture',
      );
      expect(
        BkoDeepLinks.resolveGoRouterRedirect(Uri.parse('/app/podcasts/mon-show')),
        '/podcasts/mon-show',
      );
    });
  });

  group('appRouter deep link matching', () {
    test('matches all shared deep link routes without 404', () {
      final routesToVerify = <String>[
        '/podcasts/mon-show',
        '/podcasts/mon-show/episodes/ep-1',
        '/episodes/ep-1',
        '/explore',
        '/explore/category/culture',
        '/',
      ];

      for (final route in routesToVerify) {
        final matchList = appRouter.configuration.findMatch(Uri.parse(route));
        expect(
          matchList.isError,
          isFalse,
          reason: 'Route $route should match cleanly in appRouter',
        );
        expect(
          matchList.matches,
          isNotEmpty,
          reason: 'Route $route should have at least one route match',
        );
      }
    });
  });

  group('Native deep link manifests verification', () {
    test('AndroidManifest configures App Links strictly for bamakopodcast.studio', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('flutter_deeplinking_enabled'));
      expect(manifest, contains('android:autoVerify="true"'));
      expect(manifest, contains('android:host="bamakopodcast.studio"'));
      expect(manifest, contains('android:host="www.bamakopodcast.studio"'));
      expect(manifest, isNot(contains('bamakopodcast.com')));
      expect(manifest, contains('android:pathPrefix="/podcasts"'));
      expect(manifest, contains('android:pathPrefix="/episodes"'));
      expect(manifest, contains('android:pathPrefix="/explore"'));
      expect(manifest, contains('android:pathPrefix="/categories"'));
      expect(manifest, contains('android:path="/clips"'));
      expect(manifest, contains('android:pathPrefix="/app"'));
      expect(manifest, contains('android:scheme="bamakopodcast"'));
      expect(manifest, contains('android:scheme="bko"'));
    });

    test('iOS Runner.entitlements and Info.plist configure Universal Links for bamakopodcast.studio', () {
      final entitlements =
          File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(entitlements, contains('com.apple.developer.associated-domains'));
      expect(entitlements, contains('applinks:bamakopodcast.studio'));
      expect(entitlements, contains('applinks:www.bamakopodcast.studio'));
      expect(entitlements, isNot(contains('bamakopodcast.com')));

      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('<key>FlutterDeepLinkingEnabled</key>'));
      expect(infoPlist, contains('<string>bamakopodcast</string>'));
      expect(infoPlist, contains('<string>bko</string>'));
    });
  });
}
