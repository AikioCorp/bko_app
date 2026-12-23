import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../auth/auth_controller.dart';
import '../downloads/download_manager.dart';
import '../home/widgets/bko_drawer.dart';
import '../library/library_screen.dart';
import '../player/full_audio_player_sheet.dart';
import '../player/video_platform_bridge.dart';
import 'bko_mini_player.dart';
import 'shell_providers.dart';

class AppShell extends ConsumerStatefulWidget {
  final StatefulNavigationShell? navigationShell;
  final Widget? child;
  const AppShell({super.key, this.navigationShell, this.child});

  /// Opens the root shell drawer (above the bottom navigation bar), falling
  /// back to the nearest ancestor [Scaffold] with a drawer when mounted
  /// standalone in tests.
  static bool openDrawer(BuildContext context) {
    final shellState = context.findAncestorStateOfType<_AppShellState>();
    if (shellState?._scaffoldKey.currentState?.hasDrawer == true) {
      shellState!._scaffoldKey.currentState!.openDrawer();
      return true;
    }
    final scaffold = Scaffold.maybeOf(context);
    if (scaffold != null && scaffold.hasDrawer) {
      scaffold.openDrawer();
      return true;
    }
    return false;
  }

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  String? _videoBeforeBackground;
  DateTime? _lastHistorySync;
  DateTime? _lastDownloadSync;
  String? _lastTrackedEpisodeId;
  Timer? _activityPingTimer;
  Timer? _initialActivityTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialActivityTimer = Timer(const Duration(seconds: 5), () {
      _sendActivityPing(15);
    });
    _activityPingTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _sendActivityPing(60);
    });
    Future.microtask(() => _triggerDownloadsSync(force: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _initialActivityTimer?.cancel();
    _activityPingTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final active = ref.read(activeEpisodeProvider);
      if (state == AppLifecycleState.inactive) {
        _videoBeforeBackground = active.mode == 'VIDEO' && active.isPlaying && active.hasAudio
            ? active.episodeId : null;
      } else if (state == AppLifecycleState.paused) {
        final id = _videoBeforeBackground;
        _videoBeforeBackground = null;
        if (id != null && active.episodeId == id && active.mode == 'VIDEO' && !ref.read(nativeVideoPipProvider)) {
          unawaited(_continueAsAudio(id));
        }
      }
    }
    if (state == AppLifecycleState.resumed) {
      _videoBeforeBackground = null;
      _triggerDownloadsSync();
    }
  }

  Future<void> _continueAsAudio(String id) async {
    final player = ref.read(activeEpisodeProvider.notifier);
    final wasPlaying = ref.read(activeEpisodeProvider).isPlaying;
    if (!await player.setMode('AUDIO') || !mounted || wasPlaying) return;
    final current = ref.read(activeEpisodeProvider);
    if (current.episodeId == id && current.mode == 'AUDIO' && !current.isPlaying) {
      await player.togglePlayPause();
    }
  }

  Future<void> _triggerDownloadsSync({bool force = false}) async {
    if (!mounted) return;
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || (auth.token?.isEmpty ?? true)) return;

    final now = DateTime.now();
    if (!force &&
        _lastDownloadSync != null &&
        now.difference(_lastDownloadSync!) < const Duration(seconds: 15)) {
      return;
    }
    _lastDownloadSync = now;
    await ref.read(downloadProvider.notifier).syncAll();
  }

  Future<void> _sendActivityPing(int activeSeconds) async {
    if (!mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }

    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;

    final isIos = !kIsWeb && Platform.isIOS;
    try {
      await BkoApi.post(
        '/me/activity-ping',
        {
          'activeSeconds': activeSeconds,
          'deviceType': kIsWeb ? 'WEB' : (isIos ? 'IOS' : 'ANDROID'),
          'deviceName': kIsWeb
              ? 'Navigateur Web'
              : (isIos ? 'Application iOS (iPhone)' : 'Application Android'),
        },
        token: token,
      );
    } catch (_) {
      // Silencieux en cas de perte réseau passagère
    }
  }

  int _calculateSelectedIndex(BuildContext context) {
    if (widget.navigationShell != null) {
      return widget.navigationShell!.currentIndex;
    }
    final location = GoRouterState.of(context).uri.toString();
    if (location.startsWith('/explore') || location.startsWith('/search')) {
      return 1;
    }
    if (location.startsWith('/clips')) {
      return 2;
    }
    if (location.startsWith('/library') || location.startsWith('/favorites')) {
      return 3;
    }
    if (location.startsWith('/profile')) return 4;
    return 0;
  }

  Future<void> _syncHistory(ActiveEpisodeState episode) async {
    if (!episode.hasActiveEpisode || episode.episodeId.isEmpty) {
      return;
    }
    final isNewEpisode = _lastTrackedEpisodeId != episode.episodeId;
    final now = DateTime.now();

    // Pour un nouvel épisode, on enregistre immédiatement dès le début d'écoute.
    // Pour le même épisode, on cadence à une mise à jour toutes les 15 secondes.
    if (!isNewEpisode) {
      if (_lastHistorySync != null &&
          now.difference(_lastHistorySync!) < const Duration(seconds: 15)) {
        return;
      }
    }

    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;

    _lastHistorySync = now;
    _lastTrackedEpisodeId = episode.episodeId;

    try {
      await BkoApi.post(
        '/me/history',
        {
          'episodeId': episode.episodeId,
          'positionSeconds': episode.currentPosition.inSeconds,
          'durationSeconds': episode.totalDuration.inSeconds,
        },
        token: token,
      );
      if (mounted) {
        ref.read(libraryUpdateSignalProvider.notifier).state++;
      }
    } catch (_) {
      _lastHistorySync = null;
    }
  }

  void _onItemTapped(int index, BuildContext context) {
    ref.read(shellNavVisibilityProvider.notifier).setVisible(true);
    ref.read(activeShellTabIndexProvider.notifier).state = index;
    if (index == 2) {
      unawaited(ref.read(activeEpisodeProvider.notifier).pause());
    }
    if (widget.navigationShell != null) {
      widget.navigationShell!.goBranch(
        index,
        initialLocation: index == widget.navigationShell!.currentIndex,
      );
      return;
    }
    switch (index) {
      case 0:
        context.go('/');
        break;
      case 1:
        context.go('/explore');
        break;
      case 2:
        context.go('/clips');
        break;
      case 3:
        context.go('/library');
        break;
      case 4:
        context.go('/profile');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _calculateSelectedIndex(context);
    if (ref.read(activeShellTabIndexProvider) != selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref.read(activeShellTabIndexProvider) != selectedIndex) {
          ref.read(activeShellTabIndexProvider.notifier).state = selectedIndex;
        }
      });
    }

    ref.listen<AuthState>(authProvider, (prev, next) {
      if (next.isAuthenticated &&
          (next.token?.isNotEmpty ?? false) &&
          (!(prev?.isAuthenticated ?? false) || prev?.token != next.token)) {
        _triggerDownloadsSync(force: true);
      }
    });

    ref.listen<ActiveEpisodeState>(activeEpisodeProvider, (prev, next) {
      _syncHistory(next);
      if (next.errorMessage != null &&
          next.errorMessage != prev?.errorMessage &&
          context.mounted) {
        BkoToast.showError(
          context,
          title: 'Lecture interrompue',
          message: next.errorMessage!,
        );
      }
    });
    return Scaffold(
      key: _scaffoldKey,
      extendBody: true,
      drawer: const BkoDrawer(),
      drawerEnableOpenDragGesture: defaultTargetPlatform != TargetPlatform.iOS,
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (selectedIndex == 2) return false;
              return handleShellScrollNotification(notification, ref);
            },
            child: widget.navigationShell ??
                widget.child ??
                const SizedBox.shrink(),
          ),
        ],
      ),
      bottomNavigationBar: AudioLivingBottomBar(
        selectedIndex: selectedIndex,
        onSelect: (index) => _onItemTapped(index, context),
      ),
    );
  }
}

/// Shared navigation surface; playback continues through both layouts.
class AudioLivingBottomBar extends ConsumerWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const AudioLivingBottomBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  static const _icons = [
    IconsaxPlusLinear.home_2,
    IconsaxPlusLinear.discover,
    IconsaxPlusLinear.video_play,
    IconsaxPlusLinear.folder_2,
    IconsaxPlusLinear.profile_circle,
  ];
  static const _activeIcons = [
    IconsaxPlusBold.home_2,
    IconsaxPlusBold.discover,
    IconsaxPlusBold.video_play,
    IconsaxPlusBold.folder_2,
    IconsaxPlusBold.profile_circle,
  ];
  static const _labels = [
    'Accueil',
    'Explorer',
    'Clips',
    'Bibliothèque',
    'Profil',
  ];
  static const _duration = Duration(milliseconds: 360);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scrollExpanded = ref.watch(shellNavVisibilityProvider);
    // Position updates belong to the mini-player, not the navigation layout.
    ref.watch(activeEpisodeProvider.select((active) => (
          active.hasActiveEpisode,
          active.mode,
          active.isPlaying,
          active.title,
          active.coverUrl,
        )));
    final active = ref.read(activeEpisodeProvider);
    final expanded = !active.hasActiveEpisode || scrollExpanded;
    final showPlayer =
        active.hasActiveEpisode && active.mode != 'VIDEO' && !ref.watch(isFullPlayerOpenProvider);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : _duration;

    return RepaintBoundary(
      key: const ValueKey('audio-nav-repaint'),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AnimatedSize(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (expanded && showPlayer)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: BkoMiniPlayer(),
                    ),
                  LayoutBuilder(builder: (context, constraints) {
                    return AnimatedContainer(
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      width: expanded || showPlayer ? constraints.maxWidth : 64,
                      height: expanded ? 68 : 60,
                      child: _AudioGlass(
                        child: OverflowBox(
                          minWidth: expanded || showPlayer
                              ? constraints.maxWidth
                              : 64,
                          maxWidth: expanded || showPlayer
                              ? constraints.maxWidth
                              : 64,
                          child: expanded
                              ? _expanded(context, ref, duration)
                              : _compact(context, ref, active, showPlayer),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _expanded(BuildContext context, WidgetRef ref, Duration duration) {
    final safeIndex = selectedIndex.clamp(0, _icons.length - 1);
    return Padding(
      key: const ValueKey('audio-nav-expanded'),
      padding: const EdgeInsets.all(6),
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth / _icons.length;
        return Stack(
          children: [
            AnimatedAlign(
              key: const ValueKey('audio-nav-indicator'),
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional(
                -1 + safeIndex * 2 / (_icons.length - 1),
                0,
              ),
              child: Container(
                width: width,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: BkoTheme.goldAccent,
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
            ),
            Row(
              children: List.generate(_icons.length, (index) {
                final selected = safeIndex == index;
                final color = selected
                    ? BkoTheme.onBrand
                    : BkoTheme.getTextSecondary(context);
                return Expanded(
                  child: Semantics(
                    selected: selected,
                    child: TextButton(
                      key: ValueKey('audio-tab-$index'),
                      style: TextButton.styleFrom(
                        foregroundColor: color,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () {
                        BkoHaptics.select();
                        ref
                            .read(shellNavVisibilityProvider.notifier)
                            .setVisible(true);
                        onSelect(index);
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            selected ? _activeIcons[index] : _icons[index],
                            size: 21,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _labels[index],
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: BkoTheme.fontLato(
                              fontSize: 9.5,
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        );
      }),
    );
  }

  Widget _compact(BuildContext context, WidgetRef ref,
      ActiveEpisodeState active, bool showPlayer) {
    final safeIndex = selectedIndex.clamp(0, _icons.length - 1);
    return Row(
      key: const ValueKey('audio-nav-compact'),
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: IconButton(
            key: const ValueKey('audio-nav-expand'),
            tooltip: 'Déployer le menu : ${_labels[safeIndex]}',
            style: IconButton.styleFrom(
              backgroundColor: BkoTheme.goldAccent,
              foregroundColor: BkoTheme.onBrand,
              fixedSize: const Size(48, 48),
            ),
            icon: Icon(_activeIcons[safeIndex], size: 22),
            onPressed: () {
              BkoHaptics.select();
              // Keep the active branch and its scroll position intact.
              ref.read(shellNavVisibilityProvider.notifier).setVisible(true);
            },
          ),
        ),
        if (showPlayer) ...[
          Expanded(
            child: InkWell(
              onTap: () => FullAudioPlayerSheet.show(context),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: active.coverUrl.isEmpty
                        ? _coverPlaceholder(context)
                        : Image.network(active.coverUrl,
                            width: 36,
                            height: 36,
                            fit: BoxFit.cover,
                            errorBuilder: (_, error, stack) =>
                                _coverPlaceholder(context)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(active.title.isEmpty ? 'Épisode' : active.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BkoTheme.fontLato(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: BkoTheme.getTextPrimary(context))),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _AudioWave(playing: active.isPlaying),
          IconButton(
            key: const ValueKey('audio-compact-play'),
            tooltip:
                active.isPlaying ? 'Mettre en pause' : 'Reprendre la lecture',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: BkoTheme.goldAccent,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                active.isPlaying ? IconsaxPlusBold.pause : IconsaxPlusBold.play,
                size: 18,
                color: BkoTheme.onBrand,
              ),
            ),
            onPressed: () =>
                ref.read(activeEpisodeProvider.notifier).togglePlayPause(),
          ),
        ],
      ],
    );
  }

  Widget _coverPlaceholder(BuildContext context) => Container(
        width: 36,
        height: 36,
        color: BkoTheme.getBgSurfaceElevated(context),
        child: Icon(IconsaxPlusLinear.music,
            size: 18, color: BkoTheme.getAccent(context)),
      );
}

class _AudioGlass extends StatelessWidget {
  final Widget child;
  const _AudioGlass({required this.child});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: BkoTheme.getLiquidGlassBg(context).withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: BkoTheme.getLiquidGlassBorder(context)),
          ),
          child: child,
        ),
      );
}

class _AudioWave extends StatefulWidget {
  final bool playing;
  const _AudioWave({required this.playing});

  @override
  State<_AudioWave> createState() => _AudioWaveState();
}

class _AudioWaveState extends State<_AudioWave>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 720));

  void _sync() {
    if (widget.playing &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _AudioWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        key: const ValueKey('audio-wave-repaint'),
        child: Semantics(
          label: widget.playing ? 'Lecture en cours' : 'Lecture en pause',
          child: SizedBox(
            key: const ValueKey('audio-wave'),
            width: 18,
            height: 22,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(4, (index) {
                  final t = Curves.easeInOut.transform(_controller.value);
                  final scale = widget.playing
                      ? (index.isEven ? 0.3 + 0.7 * t : 1 - 0.7 * t)
                      : 0.25;
                  return Transform.scale(
                    scaleY: scale,
                    child: Container(
                        width: 3,
                        height: 22,
                        decoration: BoxDecoration(
                            color: BkoTheme.goldAccent,
                            borderRadius: BorderRadius.circular(2))),
                  );
                }),
              ),
            ),
          ),
        ),
      );
}
