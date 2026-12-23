import '../../features/auth/auth_controller.dart';
import '../../features/clips/providers/clips_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/settings/support_tickets_screen.dart';
import 'package:flutter/material.dart';
import '../../features/studio/studio_podcast_screen.dart';
import '../../features/studio/studio_access_gate.dart';
import '../../features/studio/claim_podcast_screen.dart';
import '../../features/studio/studio_tarifs_screen.dart';
import '../../features/admin/admin_dashboard_screen.dart';
import '../../features/admin/admin_users_screen.dart';
import 'package:go_router/go_router.dart';
import '../../features/splash/splash_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/onboarding/user_taste_onboarding_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/home/home_screen.dart';
import '../../features/home/podcast_details_screen.dart';
import '../../features/explore/explore_screen.dart';
import '../../features/explore/explore_collection_screen.dart';
import '../../features/explore/explore_tiles_config.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/register_screen.dart';
import '../../features/auth/verify_otp_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/profile/profile_edit_screen.dart';
import '../../features/library/library_screen.dart';
import '../../features/home/episode_details_screen.dart';
import '../../features/studio/studio_screen.dart';
import '../../features/studio/create_podcast_screen.dart';
import '../../features/studio/create_episode_screen.dart';
import '../../features/studio/rss_import_screen.dart';
import '../../features/studio/youtube_channel_import_screen.dart';
import '../../features/studio/podcast_team_screen.dart';
import '../../features/auth/forgot_password_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/library/playlist_details_screen.dart';
import '../../features/downloads/downloads_screen.dart';
import '../../features/shell/subpage_audio_shell.dart';
import '../../features/discovery/section_discovery_screen.dart';
import '../../features/settings/playback_preferences_screen.dart';
import '../../features/settings/appearance_settings_screen.dart';
import '../../features/settings/storage_settings_screen.dart';
import '../../features/settings/notification_preferences_screen.dart';
import '../../features/settings/security_settings_screen.dart';
import '../../features/settings/privacy_data_screen.dart';
import '../../features/settings/help_support_screen.dart';
import '../../features/settings/about_screen.dart';
import '../../features/settings/become_creator_screen.dart';
import '../../features/auth/suspended_screen.dart';
import '../../features/clips/screens/clips_feed_screen.dart';
import '../widgets/netflix_detail_sheet.dart';
import 'deep_link_config.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'rootNav');
final GlobalKey<NavigatorState> shellNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'shellNav');

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/splash',
  redirect: (context, state) => BkoDeepLinks.resolveGoRouterRedirect(state.uri),
  errorBuilder: (context, state) => const SubpageAudioShell(
    child: HomeScreen(),
  ),
  routes: [
    GoRoute(
        path: "/support",
        builder: (context, state) => SupportTicketsScreen(
              contextMode: state.uri.queryParameters['context'],
              appealDetails: state.extra as Map<String, dynamic>?,
            )),
    GoRoute(
      path: '/suspended',
      builder: (context, state) => SuspendedScreen(
        details: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      pageBuilder: (context, state) {
        final disableAnimations = MediaQuery.disableAnimationsOf(context);
        return CustomTransitionPage<void>(
          key: state.pageKey,
          child: const OnboardingScreen(),
          transitionDuration:
              disableAnimations ? Duration.zero : const Duration(milliseconds: 280),
          reverseTransitionDuration:
              disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (disableAnimations) return child;
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOut,
              ),
              child: child,
            );
          },
        );
      },
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/register',
      builder: (context, state) => const RegisterScreen(),
    ),
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) => ForgotPasswordScreen(
        initialEmail: state.uri.queryParameters['email'],
        initialCode: state.uri.queryParameters['code'] ??
            state.uri.queryParameters['otpCode'],
      ),
    ),
    GoRoute(
      path: '/reset-password',
      builder: (context, state) => ForgotPasswordScreen(
        initialEmail: state.uri.queryParameters['email'],
        initialCode: state.uri.queryParameters['code'] ??
            state.uri.queryParameters['otpCode'],
      ),
    ),
    GoRoute(
      path: '/verify-otp',
      builder: (context, state) => VerifyOtpScreen(
        email: state.uri.queryParameters['email'] ?? '',
        redirect: state.uri.queryParameters['redirect'],
        initialCode: state.uri.queryParameters['code'],
      ),
    ),
    GoRoute(
      path: '/taste-onboarding',
      builder: (context, state) => UserTasteOnboardingScreen(
        isEditing: state.uri.queryParameters['mode'] == 'edit',
        redirect: state.uri.queryParameters['redirect'],
      ),
    ),
    GoRoute(
      path: '/studio-tarifs',
      builder: (context, state) => const StudioTarifsScreen(),
    ),
    GoRoute(
      path: '/admin',
      builder: (context, state) => const AdminDashboardScreen(),
    ),
    GoRoute(
      path: '/admin/users',
      builder: (context, state) => const AdminUsersScreen(),
    ),
    // Fiches émission & épisode avec transition non-opaque façon Netflix
    // (ouverture fluide + swipe-to-dismiss en carte arrondie sur fond flouté,
    // tout en conservant intacte la position de scroll de l'écran précédent).
    GoRoute(
      path: '/podcasts/:slug',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) {
        final slug = state.pathParameters['slug'] ?? '';
        return buildNetflixDetailPage(
          key: state.pageKey,
          name: state.name,
          child: SubpageAudioShell(
            child: PodcastDetailsScreen(slug: slug),
          ),
        );
      },
    ),
    GoRoute(
      path: '/podcasts/:slug/episodes/:episodeSlug',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) {
        final slug = state.pathParameters['slug'] ?? '';
        final episodeSlug = state.pathParameters['episodeSlug'] ?? '';
        return buildNetflixDetailPage(
          key: state.pageKey,
          name: state.name,
          child: SubpageAudioShell(
            child: EpisodeDetailsScreen(
              podcastSlug: slug,
              episodeSlug: episodeSlug,
              playFromClip: state.uri.queryParameters['play'] == '1',
              startSeconds: int.tryParse(state.uri.queryParameters['t'] ?? ''),
            ),
          ),
        );
      },
    ),
    GoRoute(path: '/podcast-clips', parentNavigatorKey: rootNavigatorKey,
      builder: (context, state) => ProviderScope(overrides: [
        clipsFeedProvider.overrideWith((ref) => ClipsFeedNotifier(
          service: ref.watch(clipsServiceProvider), tokenReader: () => ref.read(authProvider).token)),
      ], child: ClipsFeedScreen(initialClipId: state.uri.queryParameters['start'],
        podcastId: state.uri.queryParameters['podcastId'], isShellTab: false))),
    GoRoute(
      path: '/episodes/:episodeSlug',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) {
        final episodeSlug = state.pathParameters['episodeSlug'] ?? '';
        return buildNetflixDetailPage(
          key: state.pageKey,
          name: state.name,
          child: SubpageAudioShell(
            child: EpisodeDetailsScreen(
              podcastSlug: '',
              episodeSlug: episodeSlug,
              playFromClip: state.uri.queryParameters['play'] == '1',
              startSeconds: int.tryParse(state.uri.queryParameters['t'] ?? ''),
            ),
          ),
        );
      },
    ),

    // Stateful branch navigation preserving tabs, scroll positions & input states
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return AppShell(navigationShell: navigationShell);
      },
      branches: [
        // Branch 0: Accueil
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const HomeScreen(),
            ),
          ],
        ),
        // Branch 1: Explorer & Recherche
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/explore',
              builder: (context, state) => ExploreScreen(
                initialQuery: state.uri.queryParameters['q'],
                initialCategory: state.uri.queryParameters['category'],
                initialLang: state.uri.queryParameters['lang'],
                initialDuration: state.uri.queryParameters['duration'],
                initialSort: state.uri.queryParameters['sort'],
                initialView: state.uri.queryParameters['view'],
                isStandalone: false,
              ),
            ),
          ],
        ),
        // Branch 2: Clips
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/clips',
              builder: (context, state) {
                final extraClipId =
                    state.extra is String ? state.extra as String : null;
                final initialClipId = state.uri.queryParameters['start'] ??
                    state.uri.queryParameters['clipId'] ??
                    extraClipId;
                return ClipsFeedScreen(
                  isShellTab: true,
                  initialClipId: initialClipId,
                  podcastId: state.uri.queryParameters['podcastId'],
                );
              },
            ),
          ],
        ),
        // Branch 3: Bibliothèque & Favoris
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/library',
              builder: (context, state) => LibraryScreen(
                  initialTab:
                      int.tryParse(state.uri.queryParameters['tab'] ?? '') ??
                          0),
            ),
          ],
        ),
        // Branch 4: Profil
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
            ),
          ],
        ),
      ],
    ),

    // Sub-screens wrapped in SubpageAudioShell to keep mini-player persistent across navigation
    ShellRoute(
      navigatorKey: shellNavigatorKey,
      parentNavigatorKey: rootNavigatorKey,
      builder: (context, state, child) => SubpageAudioShell(child: child),
      routes: [
        GoRoute(
          path: '/explore/category/:slug',
          builder: (context, state) => ExploreCollectionScreen.category(
            slug: state.pathParameters['slug'] ?? '',
            initialTile: state.extra is ExploreTileDescriptor
                ? state.extra as ExploreTileDescriptor
                : null,
          ),
        ),
        GoRoute(
          path: '/explore/language/:code',
          builder: (context, state) => ExploreCollectionScreen.language(
            code: state.pathParameters['code'] ?? '',
            initialTile: state.extra is ExploreTileDescriptor
                ? state.extra as ExploreTileDescriptor
                : null,
          ),
        ),
        GoRoute(
          path: '/explore/charts',
          builder: (context, state) => ExploreCollectionScreen.charts(
            initialTile: state.extra is ExploreTileDescriptor
                ? state.extra as ExploreTileDescriptor
                : null,
          ),
        ),
        GoRoute(
          path: '/explore/videos',
          builder: (context, state) => ExploreCollectionScreen.videos(
            initialTile: state.extra is ExploreTileDescriptor
                ? state.extra as ExploreTileDescriptor
                : null,
          ),
        ),
        GoRoute(
          path: '/discovery/sections/:sectionId',
          builder: (context, state) => SectionDiscoveryScreen(
            sectionId: state.pathParameters['sectionId'] ?? '',
            initialSlug: state.uri.queryParameters['slug'],
            initialTitle: state.uri.queryParameters['title'],
            initialSubtitle: state.uri.queryParameters['subtitle'],
            initialType: state.uri.queryParameters['type'],
            category: state.uri.queryParameters['category'],
            country: state.uri.queryParameters['country'],
            batchId: state.uri.queryParameters['batchId'],
          ),
        ),
        GoRoute(
          path: '/discovery',
          builder: (context, state) {
            final secId = state.uri.queryParameters['sectionId'] ??
                state.uri.queryParameters['section'];
            if (secId != null && secId.isNotEmpty) {
              return SectionDiscoveryScreen(
                sectionId: secId,
                initialSlug: state.uri.queryParameters['slug'],
                initialTitle: state.uri.queryParameters['title'],
                initialSubtitle: state.uri.queryParameters['subtitle'],
                initialType: state.uri.queryParameters['type'],
                category: state.uri.queryParameters['category'],
                country: state.uri.queryParameters['country'],
                batchId: state.uri.queryParameters['batchId'],
              );
            }
            return ExploreScreen(
              initialQuery: state.uri.queryParameters['q'],
              initialCategory: state.uri.queryParameters['category'],
              initialLang: state.uri.queryParameters['lang'],
              initialDuration: state.uri.queryParameters['duration'],
              initialSort: state.uri.queryParameters['sort'],
              initialView: state.uri.queryParameters['view'],
              isStandalone: true,
            );
          },
        ),
        GoRoute(
          path: '/downloads',
          builder: (context, state) => const DownloadsScreen(),
        ),
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationsScreen(),
        ),
        GoRoute(
          path: '/profile/edit',
          builder: (context, state) => const ProfileEditScreen(),
        ),
        GoRoute(
          path: '/favorites',
          builder: (context, state) => LibraryScreen(
              initialTab:
                  int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0),
        ),
        GoRoute(
          path: '/studio',
          builder: (context, state) =>
              const StudioAccessGate(child: StudioScreen()),
        ),
        GoRoute(
          path: '/studio/podcasts/new',
          builder: (context, state) => const StudioAccessGate(
              requireProfile: true, child: CreatePodcastScreen()),
        ),
        GoRoute(
          path: '/studio/episodes/new',
          builder: (context, state) => StudioAccessGate(
              child: CreateEpisodeScreen(
                  initialPodcastId: state.uri.queryParameters['podcastId'])),
        ),
        GoRoute(
          path: '/studio/import-rss',
          builder: (context, state) => StudioAccessGate(
              child: RssImportScreen(
                  initialPodcastId: state.uri.queryParameters['podcastId'])),
        ),
        GoRoute(
          path: '/studio/import-youtube',
          builder: (context, state) => StudioAccessGate(
              child: YoutubeChannelImportScreen(
                  initialPodcastId: state.uri.queryParameters['podcastId'])),
        ),
        GoRoute(
          path: '/studio/podcasts/:id',
          builder: (context, state) => StudioAccessGate(
              child:
                  StudioPodcastScreen(podcastId: state.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/studio/podcasts/:id/team',
          builder: (context, state) => StudioAccessGate(
              child:
                  PodcastTeamScreen(podcastId: state.pathParameters['id']!)),
        ),
        GoRoute(
          path: '/studio/claims',
          builder: (context, state) =>
              const StudioAccessGate(child: ClaimPodcastScreen()),
        ),
        GoRoute(
          path: '/playlists/:id',
          builder: (context, state) {
            final id = state.pathParameters['id'] ?? '';
            return PlaylistDetailsScreen(playlistId: id);
          },
        ),
        GoRoute(
          path: '/settings/playback',
          builder: (context, state) => const PlaybackPreferencesScreen(),
        ),
        GoRoute(
          path: '/settings/appearance',
          builder: (context, state) => const AppearanceSettingsScreen(),
        ),
        GoRoute(
          path: '/settings/downloads',
          builder: (context, state) => const StorageSettingsScreen(),
        ),
        GoRoute(
          path: '/settings/notifications',
          builder: (context, state) => const NotificationPreferencesScreen(),
        ),
        GoRoute(
          path: '/settings/security',
          builder: (context, state) => const SecuritySettingsScreen(),
        ),
        GoRoute(
          path: '/settings/privacy',
          builder: (context, state) => const PrivacyDataScreen(),
        ),
        GoRoute(
          path: '/settings/help',
          builder: (context, state) => const HelpSupportScreen(),
        ),
        GoRoute(
          path: '/settings/about',
          builder: (context, state) => const AboutScreen(),
        ),
        GoRoute(
          path: '/become-creator',
          builder: (context, state) => const BecomeCreatorScreen(),
        ),
        GoRoute(
          path: '/account',
          builder: (context, state) => const ProfileEditScreen(),
        ),
      ],
    ),
  ],
);
