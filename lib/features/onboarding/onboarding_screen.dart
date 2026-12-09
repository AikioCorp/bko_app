import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/bko_theme.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  final PageController _pageController = PageController();
  late final AnimationController _ambientController;
  int _currentIndex = 0;

  final List<_OnboardingSlideData> _slides = const [
    _OnboardingSlideData(
      badge: 'DÉCOUVRIR',
      title: 'Des voix qui comptent.',
      description:
          "Explore des podcasts, des débats et des histoires qui t'inspirent.",
      type: _VisualType.discover,
    ),
    _OnboardingSlideData(
      badge: 'AUDIO & VIDÉO',
      title: 'Écoute ou regarde, partout.',
      description:
          "Passe librement de l'audio à la vidéo et continue ton écoute en arrière-plan.",
      type: _VisualType.listenOrWatch,
    ),
    _OnboardingSlideData(
      badge: 'SUR MESURE',
      title: 'Ton univers, sur mesure.',
      description:
          "Suis tes émissions préférées et reprends exactement où tu t'es arrêté.",
      type: _VisualType.personalize,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      if (_ambientController.isAnimating) {
        _ambientController.stop();
      }
    } else if (!_ambientController.isAnimating) {
      _ambientController.repeat();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  Future<void> _markOnboardingSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('has_seen_onboarding', true);
    } catch (_) {}
  }

  Future<void> _skipOnboarding() async {
    await _markOnboardingSeen();
    if (mounted) {
      context.go('/');
    }
  }

  Future<void> _finishAndExplore() async {
    await _markOnboardingSeen();
    if (mounted) {
      context.go('/');
    }
  }

  Future<void> _finishAndLogin() async {
    await _markOnboardingSeen();
    if (mounted) {
      context.push('/login');
    }
  }

  void _nextPage() {
    if (_currentIndex < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finishAndExplore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _currentIndex == _slides.length - 1;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const brandGold = BkoTheme.brandGold;
    final primaryBtnBg = BkoTheme.getPrimaryButtonBg(context);
    final primaryBtnFg = isDark ? BkoTheme.onBrand : BkoTheme.onMedia;
    final overlayStyle =
        isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: BkoTheme.getBgObsidian(context),
        body: SafeArea(
          child: Column(
            children: [
              // Top bar: sleek pill "Passer" button (fades out on last slide)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 220),
                      opacity: isLast ? 0.0 : 1.0,
                      child: IgnorePointer(
                        ignoring: isLast,
                        child: Material(
                          color: isDark
                              ? BkoTheme.getBgSurfaceElevated(context)
                                  .withValues(alpha: 0.75)
                              : BkoTheme.getBgSurface(context),
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: BkoTheme.getBorderSubtle(context),
                              width: 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: _skipOnboarding,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Passer',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: BkoTheme.getTextSecondary(context),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    IconsaxPlusLinear.arrow_right_3,
                                    size: 14,
                                    color: BkoTheme.getTextSecondary(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Slides
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (index) {
                    setState(() => _currentIndex = index);
                  },
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                // Animated visual stage (decorative illustration)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: MediaQuery.withClampedTextScaling(
                                    maxScaleFactor: 1.0,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: _buildSlideVisual(
                                        slide.type,
                                        brandGold,
                                      ),
                                    ),
                                  ),
                                ),

                                // Text copy
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? brandGold.withValues(alpha: 0.14)
                                        : brandGold,
                                    borderRadius: BorderRadius.circular(99),
                                    border: isDark
                                        ? Border.all(
                                            color: brandGold.withValues(
                                              alpha: 0.30,
                                            ),
                                            width: 1,
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    slide.badge,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.4,
                                      color:
                                          isDark ? brandGold : BkoTheme.onBrand,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  slide.title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                    letterSpacing: -0.5,
                                    color: BkoTheme.getTextPrimary(context),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  slide.description,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.45,
                                    color: BkoTheme.getTextSecondary(context),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              // Bottom indicator + actions
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Animated progress dots
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(_slides.length, (i) {
                        final active = i == _currentIndex;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: active ? 26 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: active
                                ? brandGold
                                : BkoTheme.getBorderStrong(context),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 22),

                    // Primary CTA
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: 54,
                      ),
                      child: ElevatedButton(
                        onPressed: _nextPage,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryBtnBg,
                          foregroundColor: primaryBtnFg,
                          elevation: 0,
                          minimumSize: const Size(double.infinity, 54),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                isLast ? 'Commencer' : 'Suivant',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              isLast
                                  ? IconsaxPlusBold.play
                                  : IconsaxPlusLinear.arrow_right_3,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Secondary login link on final slide
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: isLast
                          ? Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: TextButton(
                                onPressed: _finishAndLogin,
                                style: TextButton.styleFrom(
                                  foregroundColor:
                                      BkoTheme.getTextSecondary(context),
                                ),
                                child: const Text(
                                  "J'ai déjà un compte",
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox(height: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlideVisual(_VisualType type, Color accent) {
    switch (type) {
      case _VisualType.discover:
        return _DiscoverMarqueeVisual(
          controller: _ambientController,
          accent: accent,
        );
      case _VisualType.listenOrWatch:
        return _PlayerModeVisual(
          controller: _ambientController,
          accent: accent,
        );
      case _VisualType.personalize:
        return _CascadeLibraryVisual(
          controller: _ambientController,
          accent: accent,
        );
    }
  }
}

enum _VisualType { discover, listenOrWatch, personalize }

class _OnboardingSlideData {
  final String badge;
  final String title;
  final String description;
  final _VisualType type;

  const _OnboardingSlideData({
    required this.badge,
    required this.title,
    required this.description,
    required this.type,
  });
}

/// Slide 1: Minimalist central microphone with concentric radiating waves (Apple style)
class _DiscoverMarqueeVisual extends StatelessWidget {
  final AnimationController controller;
  final Color accent;

  const _DiscoverMarqueeVisual({
    required this.controller,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = BkoTheme.getBgSurface(context);

    return SizedBox(
      width: 260,
      height: 260,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = controller.value;
          final breath = 1.0 + math.sin(t * 2 * math.pi) * 0.04;

          return Stack(
            alignment: Alignment.center,
            children: [
              // 3 concentric radiating wave rings
              for (int i = 0; i < 3; i++)
                Builder(
                  builder: (_) {
                    final progress = (t + i / 3.0) % 1.0;
                    final size = 104.0 + progress * 146.0;
                    final opacity =
                        (1.0 - progress).clamp(0.0, 1.0) * (isDark ? 0.45 : 0.72);
                    return Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withValues(alpha: opacity),
                          width: isDark ? 1.5 : 1.8,
                        ),
                      ),
                    );
                  },
                ),

              // Soft radial ambient glow
              Container(
                width: 170,
                height: 170,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: isDark ? 0.24 : 0.28),
                      accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),

              // Central dark/gold microphone medallion
              Transform.scale(
                scale: breath,
                child: Container(
                  width: 98,
                  height: 98,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: surface,
                    border: Border.all(
                      color: isDark ? accent.withValues(alpha: 0.55) : accent,
                      width: isDark ? 1.5 : 2.0,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isDark ? accent.withValues(alpha: 0.14) : accent,
                      ),
                      child: Icon(
                        IconsaxPlusBold.microphone_2,
                        color: isDark ? accent : BkoTheme.onBrand,
                        size: 32,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Slide 2: Floating mini-player with waveform, progress bar, Audio/Video toggle & offline badge
class _PlayerModeVisual extends StatelessWidget {
  final AnimationController controller;
  final Color accent;

  const _PlayerModeVisual({
    required this.controller,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final t = controller.value;
        final floatY = math.sin(t * 2 * math.pi) * 6.0;
        final isVideoMode = t >= 0.5;
        final progress = (t * 2) % 1.0;

        return Transform.translate(
          offset: Offset(0, floatY),
          child: Container(
            width: 286,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: accent.withValues(alpha: isDark ? 0.28 : 0.65),
                width: isDark ? 1 : 1.4,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top row: Audio / Video animated pill + offline badge
                SizedBox(
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: surfaceElevated,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: border, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _modeChip(
                                label: 'Audio',
                                icon: IconsaxPlusBold.headphone,
                                active: !isVideoMode,
                                accent: accent,
                                textSecondary: textSecondary,
                              ),
                              _modeChip(
                                label: 'Vidéo',
                                icon: IconsaxPlusBold.video_play,
                                active: isVideoMode,
                                accent: accent,
                                textSecondary: textSecondary,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: surfaceElevated,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: border, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                IconsaxPlusBold.sound,
                                size: 13,
                                color: accent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'En continu',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                // Episode info + animated waveform
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: isDark ? accent.withValues(alpha: 0.16) : accent,
                        borderRadius: BorderRadius.circular(14),
                        border: isDark
                            ? Border.all(
                                color: accent.withValues(alpha: 0.35),
                                width: 1,
                              )
                            : null,
                      ),
                      child: Icon(
                        isVideoMode
                            ? IconsaxPlusBold.video_play
                            : IconsaxPlusBold.microphone_2,
                        color: isDark ? accent : BkoTheme.onBrand,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Épisode du jour',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isVideoMode
                                ? 'Lecture vidéo HD'
                                : 'Lecture audio en arrière-plan',
                            style: TextStyle(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Animated waveform bars
                SizedBox(
                  height: 28,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: List.generate(18, (i) {
                      final phase = (t * 2 * math.pi) + i * 0.55;
                      final wave = (math.sin(phase) + 1) / 2;
                      final barHeight = 6.0 + wave * 20.0;
                      final played = i / 18.0 <= progress;
                      return Container(
                        width: 4,
                        height: barHeight,
                        decoration: BoxDecoration(
                          color: played
                              ? accent
                              : border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      );
                    }),
                  ),
                ),

                const SizedBox(height: 14),

                // Progress bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: border,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    required bool active,
    required Color accent,
    required Color textSecondary,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? accent : Colors.transparent,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: active ? BkoTheme.onBrand : textSecondary,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: active ? BkoTheme.onBrand : textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Slide 3: Clean central library hub with 4 floating animated pills around it
class _CascadeLibraryVisual extends StatelessWidget {
  final AnimationController controller;
  final Color accent;

  const _CascadeLibraryVisual({
    required this.controller,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = BkoTheme.getBgSurface(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPrimary = BkoTheme.getTextPrimary(context);

    final pills = [
      (IconsaxPlusBold.heart, 'Favoris', const Offset(-72, -66), 0.0),
      (IconsaxPlusBold.notification, 'Nouveautés', const Offset(72, -58), 1.5),
      (IconsaxPlusBold.clock, 'Reprise', const Offset(-74, 62), 3.0),
      (IconsaxPlusBold.music_playlist, 'Playlists', const Offset(72, 64), 4.5),
    ];

    return SizedBox(
      width: 280,
      height: 240,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = controller.value * 2 * math.pi;

          return Stack(
            alignment: Alignment.center,
            children: [
              // Subtle radial glow
              Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: isDark ? 0.20 : 0.28),
                      accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),

              // Subtle orbit ring
              Container(
                width: 170,
                height: 170,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark
                        ? border.withValues(alpha: 0.7)
                        : accent.withValues(alpha: 0.45),
                    width: isDark ? 1 : 1.4,
                  ),
                ),
              ),

              // Central hub
              Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isDark ? surface : accent,
                  border: Border.all(
                    color: isDark ? accent.withValues(alpha: 0.55) : accent,
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  IconsaxPlusBold.headphone,
                  color: isDark ? accent : BkoTheme.onBrand,
                  size: 32,
                ),
              ),

              // 4 floating animated pills
              for (final pill in pills)
                Transform.translate(
                  offset: Offset(
                    pill.$3.dx,
                    pill.$3.dy + math.sin(t + pill.$4) * 5.0,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? surfaceElevated : surface,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: border,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(pill.$1, size: 15, color: accent),
                        const SizedBox(width: 6),
                        Text(
                          pill.$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
