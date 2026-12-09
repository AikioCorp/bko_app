import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/bko_theme.dart';
import '../home/home_providers.dart';
import 'widgets/bko_brand_mark_painter.dart';

class SplashScreen extends ConsumerStatefulWidget {
  /// Callback optionnel exécuté à la fin du splash (utile pour les tests).
  final FutureOr<void> Function()? onFinished;

  /// Active le préchauffage du catalogue en arrière-plan au lancement.
  final bool preloadHomeData;

  const SplashScreen({
    super.key,
    this.onFinished,
    this.preloadHomeData = true,
  });

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _totalDuration = Duration(milliseconds: 1500);
  static const Duration _reducedMotionHold = Duration(milliseconds: 300);

  late final AnimationController _controller;

  // Étape 1 : Apparition du cercle or avec rebond doux (0.00 -> 0.34)
  late final Animation<double> _circleScale;
  late final Animation<double> _circleOpacity;

  // Étape 2 : Tracé de l'onde blanche (0.18 -> 0.48) puis vibration vocale (0.42 -> 0.72)
  late final Animation<double> _waveDraw;
  late final Animation<double> _waveVibration;

  // Étape 3 : Arceau du casque (0.46 -> 0.72) et écouteurs (0.58 -> 0.80)
  late final Animation<double> _headbandProgress;
  late final Animation<double> _innerEarcupsProgress;
  late final Animation<double> _outerEarcupsProgress;

  // Étape 4 : Fondu propre du titre Bamako Podcast (0.68 -> 0.94)
  late final Animation<double> _titleOpacity;
  late final Animation<Offset> _titleSlide;

  bool _started = false;
  bool _hasNavigated = false;
  Timer? _reducedMotionTimer;

  @override
  void initState() {
    super.initState();

    // Préchauffage des données du catalogue en arrière-plan pendant le splash
    if (widget.preloadHomeData) {
      Future.microtask(() {
        if (mounted) {
          ref.read(homeDataProvider);
        }
      });
    }

    _controller = AnimationController(
      vsync: this,
      duration: _totalDuration,
    );

    _circleScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.00, 0.34, curve: Curves.easeOutBack),
      ),
    );

    _circleOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.00, 0.16, curve: Curves.easeOut),
      ),
    );

    _waveDraw = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.18, 0.48, curve: Curves.easeInOutCubic),
      ),
    );

    _waveVibration = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.42, 0.72, curve: Curves.easeInOut),
      ),
    );

    _headbandProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.46, 0.72, curve: Curves.easeOutCubic),
      ),
    );

    _innerEarcupsProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.58, 0.76, curve: Curves.easeOutBack),
      ),
    );

    _outerEarcupsProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.63, 0.82, curve: Curves.easeOutBack),
      ),
    );

    _titleOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.68, 0.94, curve: Curves.easeOut),
      ),
    );

    _titleSlide = Tween<Offset>(
      begin: const Offset(0, 0.18),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.68, 0.94, curve: Curves.easeOutCubic),
      ),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        _finishSplash();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.value = 1.0;
      _reducedMotionTimer = Timer(_reducedMotionHold, _finishSplash);
    } else {
      _controller.forward();
    }
  }

  Future<void> _finishSplash() async {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;

    if (widget.onFinished != null) {
      await widget.onFinished!();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final hasSeen = prefs.getBool('has_seen_onboarding') ?? false;
      if (!mounted) return;
      context.go(hasSeen ? '/' : '/onboarding');
    } catch (_) {
      if (mounted) {
        context.go('/');
      }
    }
  }

  @override
  void dispose() {
    _reducedMotionTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = BkoTheme.getBgObsidian(context);
    final textColor = BkoTheme.getTextPrimary(context);
    final waveColor = isDark ? BkoTheme.onMedia : BkoTheme.onBrand;
    final overlayStyle =
        isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: backgroundColor,
        body: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final circleScale =
                    disableAnimations ? 1.0 : _circleScale.value;
                final circleOpacity =
                    disableAnimations ? 1.0 : _circleOpacity.value;
                final waveDraw = disableAnimations ? 1.0 : _waveDraw.value;
                final waveVibration =
                    disableAnimations ? 0.0 : _waveVibration.value;
                final headband =
                    disableAnimations ? 1.0 : _headbandProgress.value;
                final innerEarcups =
                    disableAnimations ? 1.0 : _innerEarcupsProgress.value;
                final outerEarcups =
                    disableAnimations ? 1.0 : _outerEarcupsProgress.value;
                final titleOpacity =
                    disableAnimations ? 1.0 : _titleOpacity.value;
                final titleOffset =
                    disableAnimations ? Offset.zero : _titleSlide.value;

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: 'Logo Bamako Podcast',
                      image: true,
                      child: BkoBrandMark(
                        size: 148,
                        circleScale: circleScale,
                        circleOpacity: circleOpacity,
                        waveDrawProgress: waveDraw,
                        waveVibrationProgress: waveVibration,
                        headbandProgress: headband,
                        innerEarcupsProgress: innerEarcups,
                        outerEarcupsProgress: outerEarcups,
                        goldColor: BkoTheme.brandGold,
                        waveColor: waveColor,
                      ),
                    ),
                    const SizedBox(height: 22),
                    FractionalTranslation(
                      translation: titleOffset,
                      child: Opacity(
                        opacity: titleOpacity.clamp(0.0, 1.0),
                        child: Text(
                          'Bamako Podcast',
                          textAlign: TextAlign.center,
                          style: BkoTheme.fontPoppins(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: textColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
