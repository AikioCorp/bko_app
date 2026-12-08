import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../theme/bko_theme.dart';
import 'bko_bounceable.dart';
import 'bko_haptics.dart';

/// Drapeau léger partagé entre la route et la feuille pour éviter une double
/// animation quand la fermeture a déjà été animée par swipe-to-dismiss.
class NetflixDragDismissFlag {
  bool dismissedByDrag = false;
}

/// Construit une page GoRouter non-opaque façon Netflix pour les fiches
/// d'émission et d'épisode :
/// - Ouverture : léger zoom + fondu + arrivée en feuille arrondie avec fond flouté.
/// - Fermeture (`X`, retour ou swipe vers le bas) : la fiche rétrécit en carte
///   arrondie qui glisse vers le bas pendant que l'écran précédent réapparaît
///   avec un flou qui s'estompe, en gardant intact le scroll sous-jacent.
CustomTransitionPage<void> buildNetflixDetailPage({
  required LocalKey key,
  required Widget child,
  String? name,
}) {
  final dismissFlag = NetflixDragDismissFlag();

  return CustomTransitionPage<void>(
    key: key,
    name: name,
    opaque: false,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 340),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    child: NetflixDismissibleSheet(
      dismissFlag: dismissFlag,
      child: child,
    ),
    transitionsBuilder: (context, animation, secondaryAnimation, builtChild) {
      if (MediaQuery.disableAnimationsOf(context)) {
        return builtChild;
      }

      return AnimatedBuilder(
        animation: animation,
        child: builtChild,
        builder: (context, child) {
          if (dismissFlag.dismissedByDrag &&
              animation.status == AnimationStatus.reverse) {
            return const IgnorePointer(child: SizedBox.shrink());
          }

          if (animation.value >= 0.999) {
            return child!;
          }

          final isReverse = animation.status == AnimationStatus.reverse;
          final t = isReverse
              ? Curves.easeInCubic.transform(animation.value)
              : Curves.easeOutCubic.transform(animation.value);
          final screenHeight = MediaQuery.sizeOf(context).height;
          final scale = lerpDouble(0.88, 1.0, t)!;
          final radius = lerpDouble(28.0, 0.0, t)!;
          final offsetY =
              (1.0 - t) * (isReverse ? screenHeight * 0.22 : screenHeight * 0.10);
          final fade = (animation.value / 0.72).clamp(0.0, 1.0);
          final blurSigma = (12.0 * t).clamp(0.0, 12.0);
          final scrimAlpha = (0.48 * t).clamp(0.0, 0.48);
          final scrimColor = Theme.of(context).colorScheme.scrim;

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: BackdropFilter(
                    key: const Key('netflix_route_backdrop'),
                    filter: ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: ColoredBox(
                      color: scrimColor.withValues(alpha: scrimAlpha),
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(0, offsetY),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: Opacity(
                    opacity: fade,
                    child: ClipRRect(
                      key: const Key('netflix_route_card_clip'),
                      borderRadius: BorderRadius.circular(radius),
                      child: child,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Enveloppe interactive de swipe-to-dismiss façon Netflix :
/// quand le scroll vertical de la fiche est en haut (ou depuis la zone haute),
/// tirer vers le bas rétrécit la fiche en carte arrondie qui glisse vers le bas
/// sur fond flouté progressif, puis ferme proprement la route.
class NetflixDismissibleSheet extends StatefulWidget {
  final Widget child;
  final NetflixDragDismissFlag? dismissFlag;
  final VoidCallback? onDismissed;

  const NetflixDismissibleSheet({
    super.key,
    required this.child,
    this.dismissFlag,
    this.onDismissed,
  });

  @override
  State<NetflixDismissibleSheet> createState() =>
      _NetflixDismissibleSheetState();
}

class _NetflixDismissibleSheetState extends State<NetflixDismissibleSheet>
    with SingleTickerProviderStateMixin {
  static const double _dismissDistance = 280.0;
  static const double _dismissOffsetThreshold = 104.0;
  static const double _dismissVelocityThreshold = 580.0;

  late final AnimationController _animController;
  Animation<double>? _offsetAnimation;
  Animation<double>? _fadeAnimation;

  double _dragOffset = 0.0;
  double _cardOpacity = 1.0;
  double _scrollPixels = 0.0;

  int? _activePointerId;
  Offset _pointerDownPosition = Offset.zero;
  Axis? _axisLock;
  bool _startedAtTop = true;
  bool _startedInTopZone = false;
  bool _isDraggingSheet = false;
  bool _isDismissing = false;
  VelocityTracker? _velocityTracker;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(_onAnimationTick);
  }

  @override
  void dispose() {
    _animController.removeListener(_onAnimationTick);
    _animController.dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    if (!mounted) return;
    setState(() {
      if (_offsetAnimation != null) {
        _dragOffset = _offsetAnimation!.value;
      }
      if (_fadeAnimation != null) {
        _cardOpacity = _fadeAnimation!.value;
      }
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_isDismissing) return;
    if (_animController.isAnimating) {
      _animController.stop();
    }
    _activePointerId = event.pointer;
    _pointerDownPosition = event.position;
    _axisLock = null;
    final topZoneLimit = MediaQuery.paddingOf(context).top + 76.0;
    _startedInTopZone = event.position.dy <= topZoneLimit;
    _startedAtTop = _scrollPixels <= 1.0 || _startedInTopZone;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_isDismissing || event.pointer != _activePointerId) return;
    _velocityTracker?.addPosition(event.timeStamp, event.position);

    final totalDx = event.position.dx - _pointerDownPosition.dx;
    final totalDy = event.position.dy - _pointerDownPosition.dy;

    if (_axisLock == null) {
      if (totalDx.abs() < 8.0 && totalDy.abs() < 8.0) return;
      _axisLock =
          totalDx.abs() > totalDy.abs() ? Axis.horizontal : Axis.vertical;
    }
    if (_axisLock != Axis.vertical) return;

    final screenHeight = MediaQuery.sizeOf(context).height;

    if (!_isDraggingSheet) {
      final canStartDrag = _startedAtTop &&
          (_scrollPixels <= 1.0 || _startedInTopZone) &&
          totalDy > 10.0 &&
          event.delta.dy > 0;
      if (!canStartDrag) return;
      setState(() {
        _isDraggingSheet = true;
        _dragOffset = (totalDy - 10.0).clamp(0.0, screenHeight);
      });
      return;
    }

    final nextOffset = (_dragOffset + event.delta.dy).clamp(0.0, screenHeight);
    if (nextOffset != _dragOffset) {
      setState(() => _dragOffset = nextOffset);
    }
  }

  void _onPointerEnd(int pointer) {
    if (pointer != _activePointerId) return;
    _activePointerId = null;

    if (!_isDraggingSheet) {
      _velocityTracker = null;
      return;
    }

    _isDraggingSheet = false;
    final velocityY = _velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0.0;
    _velocityTracker = null;

    final shouldDismiss = _dragOffset >= _dismissOffsetThreshold ||
        (_dragOffset >= 32.0 && velocityY >= _dismissVelocityThreshold);

    if (shouldDismiss) {
      _completeDismiss();
    } else {
      _animateSnapBack();
    }
  }

  void _animateSnapBack() {
    _offsetAnimation = Tween<double>(
      begin: _dragOffset,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));
    _fadeAnimation = const AlwaysStoppedAnimation<double>(1.0);
    _animController
      ..duration = const Duration(milliseconds: 220)
      ..forward(from: 0.0);
  }

  Future<void> _completeDismiss() async {
    if (_isDismissing) return;
    _isDismissing = true;
    BkoHaptics.light();
    widget.dismissFlag?.dismissedByDrag = true;

    if (MediaQuery.disableAnimationsOf(context)) {
      _performPop();
      return;
    }

    final targetOffset = MediaQuery.sizeOf(context).height * 0.62;
    _offsetAnimation = Tween<double>(
      begin: _dragOffset,
      end: targetOffset,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));
    _fadeAnimation = Tween<double>(
      begin: _cardOpacity,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    ));

    _animController.duration = const Duration(milliseconds: 220);
    await _animController.forward(from: 0.0);
    _performPop();
  }

  void _performPop() {
    if (!mounted) return;
    if (widget.onDismissed != null) {
      widget.onDismissed!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else if (router != null) {
      router.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInteractive = _dragOffset > 0.5 || _isDismissing;
    final progress = (_dragOffset / _dismissDistance).clamp(0.0, 1.0);
    final blurSigma = (12.0 * (1.0 - progress)).clamp(0.0, 12.0);
    final scrimAlpha = (0.48 * (1.0 - progress)).clamp(0.0, 0.48);
    final scale = lerpDouble(1.0, 0.86, progress)!;
    final radius = lerpDouble(0.0, 28.0, progress)!;
    final topInset = MediaQuery.paddingOf(context).top;
    final scrimColor = Theme.of(context).colorScheme.scrim;
    final borderColor = BkoTheme.getBorderSubtle(context);
    final handleColor = BkoTheme.getTextSecondary(context).withValues(alpha: 0.35);

    final content = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.depth == 0) {
          _scrollPixels = notification.metrics.pixels;
        }
        return false;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          // Indicateur discret de glissement en haut de la feuille
          Positioned(
            top: topInset + 6,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: handleColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Listener(
      key: const Key('netflix_dismissible_sheet'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e.pointer),
      onPointerCancel: (e) => _onPointerEnd(e.pointer),
      child: isInteractive
          ? Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: BackdropFilter(
                      key: const Key('netflix_dismiss_backdrop'),
                      filter: ImageFilter.blur(
                        sigmaX: blurSigma,
                        sigmaY: blurSigma,
                      ),
                      child: ColoredBox(
                        color: scrimColor.withValues(alpha: scrimAlpha),
                      ),
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, _dragOffset),
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.center,
                    child: Opacity(
                      opacity: _cardOpacity.clamp(0.0, 1.0),
                      child: ClipRRect(
                        key: const Key('netflix_dismiss_card_clip'),
                        borderRadius: BorderRadius.circular(radius),
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            border: Border.all(
                              color: borderColor.withValues(
                                alpha: (progress * 0.85).clamp(0.0, 0.85),
                              ),
                              width: 1,
                            ),
                          ),
                          child: content,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : content,
    );
  }
}

/// Bouton discret `X` en haut à droite des fiches émission et épisode.
class NetflixSheetCloseButton extends StatelessWidget {
  final String? fallbackLocation;
  final VoidCallback? onPressed;

  const NetflixSheetCloseButton({
    super.key,
    this.fallbackLocation,
    this.onPressed,
  });

  void _handleClose(BuildContext context) {
    BkoHaptics.select();
    if (onPressed != null) {
      onPressed!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else if (router != null &&
        fallbackLocation != null &&
        fallbackLocation!.isNotEmpty) {
      router.go(fallbackLocation!);
    } else if (router != null) {
      router.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface =
        BkoTheme.getBgSurfaceElevated(context).withValues(alpha: 0.86);
    final border = BkoTheme.getBorderSubtle(context);
    final iconColor = BkoTheme.getTextPrimary(context);

    return Tooltip(
      message: 'Fermer',
      child: Semantics(
        button: true,
        label: 'Fermer',
        child: BkoBounceable(
          onTap: () => _handleClose(context),
          child: SizedBox(
            key: const Key('netflix_sheet_close_button'),
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(
                  IconsaxPlusLinear.close_circle,
                  size: 18,
                  color: iconColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
