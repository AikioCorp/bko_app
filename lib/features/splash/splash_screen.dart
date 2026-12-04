import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/bko_theme.dart';
import '../home/home_providers.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _waveController;

  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _textOpacity;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _waveOpacity;

  @override
  void initState() {
    super.initState();

    // Préchauffage des données du catalogue en arrière-plan pendant le splash
    Future.microtask(() {
      if (mounted) {
        ref.read(homeDataProvider);
      }
    });

    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    );

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat();

    _logoScale = Tween<double>(begin: 0.76, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.48, curve: Curves.easeOutBack),
      ),
    );

    _logoOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.30, curve: Curves.easeOut),
      ),
    );

    _textOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.24, 0.62, curve: Curves.easeOut),
      ),
    );

    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.24),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.24, 0.62, curve: Curves.easeOutCubic),
      ),
    );

    _waveOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.38, 0.74, curve: Curves.easeOut),
      ),
    );

    _introController.forward();

    _introController.addStatusListener((status) async {
      if (status == AnimationStatus.completed && mounted) {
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
    });
  }

  @override
  void dispose() {
    _introController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = BkoTheme.getAccent(context);

    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle ambient radial glow behind logo
          Center(
            child: AnimatedBuilder(
              animation: _introController,
              builder: (context, _) {
                return Opacity(
                  opacity: _logoOpacity.value * 0.22,
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          accent.withValues(alpha: 0.42),
                          accent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Main centered logo, title and animated waveform
          AnimatedBuilder(
            animation: _introController,
            builder: (context, _) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: _logoOpacity.value,
                      child: Transform.scale(
                        scale: _logoScale.value,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            color: BkoTheme.getBgSurface(context),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: BkoTheme.getBorderSubtle(context),
                              width: 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(25),
                            child: Image.asset(
                              'assets/brand/app_icon.png',
                              width: 96,
                              height: 96,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Container(
                                color: BkoTheme.goldAccent,
                                child: const Icon(
                                  IconsaxPlusBold.microphone_2,
                                  color: BkoTheme.onBrand,
                                  size: 40,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SlideTransition(
                      position: _textSlide,
                      child: Opacity(
                        opacity: _textOpacity.value,
                        child: Text(
                          'BAMAKO PODCAST',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 3.0,
                            color: BkoTheme.getTextPrimary(context),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Opacity(
                      opacity: _waveOpacity.value,
                      child: _SplashAudioWave(
                        controller: _waveController,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SplashAudioWave extends StatelessWidget {
  final AnimationController controller;
  final Color color;

  const _SplashAudioWave({
    required this.controller,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    const phases = [0.0, 0.22, 0.45, 0.68, 0.90];
    const baseHeights = [10.0, 18.0, 24.0, 16.0, 10.0];

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final t = controller.value * 2 * math.pi;
        return SizedBox(
          height: 26,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(phases.length, (i) {
              final wave = (math.sin(t + phases[i] * math.pi * 2) + 1) / 2;
              final height = 6.0 + (baseHeights[i] - 6.0) * (0.35 + 0.65 * wave);
              return Container(
                width: 3.5,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.65 + 0.35 * wave),
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}
