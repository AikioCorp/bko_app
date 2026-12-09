import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/bko_theme.dart';

/// Symbole vectoriel animé Bamako Podcast :
/// cercle or + onde sonore blanche vibrante + arceau de casque + doubles écouteurs.
/// Zéro ombre, 100 % vectoriel 60fps, basé sur les couleurs de [BkoTheme].
class BkoBrandMark extends StatelessWidget {
  final double size;

  /// Progression de l'apparition du cercle or (0..1, peut dépasser 1 avec easeOutBack).
  final double circleScale;

  /// Opacité du cercle or (0..1).
  final double circleOpacity;

  /// Progression du tracé gauche -> droite de l'onde sonore (0..1).
  final double waveDrawProgress;

  /// Progression de la vibration vocale de l'onde (0..1).
  final double waveVibrationProgress;

  /// Progression du tracé de l'arceau du casque (0..1).
  final double headbandProgress;

  /// Progression de l'installation des écouteurs intérieurs (0..1, peut dépasser 1 avec easeOutBack).
  final double innerEarcupsProgress;

  /// Progression de l'installation des écouteurs extérieurs (0..1, peut dépasser 1 avec easeOutBack).
  final double outerEarcupsProgress;

  final Color goldColor;
  final Color waveColor;

  const BkoBrandMark({
    super.key,
    this.size = 148,
    this.circleScale = 1.0,
    this.circleOpacity = 1.0,
    this.waveDrawProgress = 1.0,
    this.waveVibrationProgress = 0.0,
    this.headbandProgress = 1.0,
    this.innerEarcupsProgress = 1.0,
    this.outerEarcupsProgress = 1.0,
    this.goldColor = BkoTheme.brandGold,
    this.waveColor = BkoTheme.onMedia,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: BkoBrandMarkPainter(
            circleScale: circleScale,
            circleOpacity: circleOpacity,
            waveDrawProgress: waveDrawProgress,
            waveVibrationProgress: waveVibrationProgress,
            headbandProgress: headbandProgress,
            innerEarcupsProgress: innerEarcupsProgress,
            outerEarcupsProgress: outerEarcupsProgress,
            goldColor: goldColor,
            waveColor: waveColor,
          ),
        ),
      ),
    );
  }
}

class BkoBrandMarkPainter extends CustomPainter {
  final double circleScale;
  final double circleOpacity;
  final double waveDrawProgress;
  final double waveVibrationProgress;
  final double headbandProgress;
  final double innerEarcupsProgress;
  final double outerEarcupsProgress;
  final Color goldColor;
  final Color waveColor;

  const BkoBrandMarkPainter({
    required this.circleScale,
    required this.circleOpacity,
    required this.waveDrawProgress,
    required this.waveVibrationProgress,
    required this.headbandProgress,
    required this.innerEarcupsProgress,
    required this.outerEarcupsProgress,
    required this.goldColor,
    required this.waveColor,
  });

  // Points normalisés de l'onde sonore (x en fraction de R, y en fraction de R ; y négatif = vers le haut).
  // Reproduit exactement les 5 pics et 5 creux symétriques façon audio/ECG du symbole officiel.
  static const List<Offset> _wavePoints = <Offset>[
    Offset(-0.84, 0.00),
    Offset(-0.46, 0.00),
    Offset(-0.39, -0.10),
    Offset(-0.31, 0.16),
    Offset(-0.22, -0.27),
    Offset(-0.13, 0.44),
    Offset(-0.01, -0.70),
    Offset(0.11, 0.62),
    Offset(0.21, -0.30),
    Offset(0.29, 0.20),
    Offset(0.37, -0.14),
    Offset(0.43, 0.09),
    Offset(0.49, 0.00),
    Offset(0.84, 0.00),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final cx = size.width / 2;
    // Légèrement sous le centre vertical car l'arceau couronne le haut du cercle.
    final cy = size.height * 0.54;
    final r = side * 0.325;

    final clampedCircleOpacity = circleOpacity.clamp(0.0, 1.0);
    final clampedWaveDraw = waveDrawProgress.clamp(0.0, 1.0);
    final clampedVibration = waveVibrationProgress.clamp(0.0, 1.0);
    final clampedHeadband = headbandProgress.clamp(0.0, 1.0);

    // 1. Grand cercle or central
    if (clampedCircleOpacity > 0 && circleScale > 0) {
      final circlePaint = Paint()
        ..color = goldColor.withValues(alpha: clampedCircleOpacity)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;

      canvas.drawCircle(
        Offset(cx, cy),
        math.max(0.0, r * circleScale),
        circlePaint,
      );
    }

    // 2. Onde sonore blanche tracée de gauche à droite puis vibrante
    if (clampedWaveDraw > 0) {
      final wavePath = _buildWavePath(
        cx: cx,
        cy: cy,
        r: r,
        vibration: clampedVibration,
      );

      final wavePaint = Paint()
        ..color = waveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.048
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;

      if (clampedWaveDraw >= 1.0) {
        canvas.drawPath(wavePath, wavePaint);
      } else {
        for (final metric in wavePath.computeMetrics()) {
          final extracted = metric.extractPath(
            0.0,
            metric.length * clampedWaveDraw,
          );
          canvas.drawPath(extracted, wavePaint);
        }
      }
    }

    // 3. Arceau fin du casque autour du haut du cercle
    final arcRadius = r * 1.175;
    final arcStroke = r * 0.082;
    if (clampedHeadband > 0) {
      final arcPaint = Paint()
        ..color = goldColor.withValues(alpha: clampedHeadband.clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = arcStroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true;

      // L'arceau se trace symétriquement depuis le sommet (-pi/2) vers les deux côtés (pi et 0)
      final halfSweep = (math.pi / 2) * clampedHeadband;
      final arcRect = Rect.fromCircle(
        center: Offset(cx, cy),
        radius: arcRadius,
      );
      // Côté gauche : de -pi/2 vers -pi
      canvas.drawArc(arcRect, -math.pi / 2, -halfSweep, false, arcPaint);
      // Côté droit : de -pi/2 vers 0
      canvas.drawArc(arcRect, -math.pi / 2, halfSweep, false, arcPaint);
    }

    // 4. Doubles barres d'écouteurs arrondies de chaque côté
    final innerWidth = r * 0.152;
    final innerTop = cy - r * 0.02;
    final innerBottom = cy + r * 0.54;

    final outerWidth = r * 0.136;
    final outerCenterOffset = r * 1.40;
    final outerTop = cy - r * 0.13;
    final outerBottom = cy + r * 0.72;

    if (innerEarcupsProgress > 0) {
      _drawEarcupPair(
        canvas: canvas,
        cx: cx,
        offsetX: arcRadius,
        width: innerWidth,
        top: innerTop,
        bottom: innerBottom,
        progress: innerEarcupsProgress,
        slideDistance: r * 0.12,
      );
    }

    if (outerEarcupsProgress > 0) {
      _drawEarcupPair(
        canvas: canvas,
        cx: cx,
        offsetX: outerCenterOffset,
        width: outerWidth,
        top: outerTop,
        bottom: outerBottom,
        progress: outerEarcupsProgress,
        slideDistance: r * 0.18,
      );
    }
  }

  Path _buildWavePath({
    required double cx,
    required double cy,
    required double r,
    required double vibration,
  }) {
    final path = Path();
    // Enveloppe douce qui démarre à 0, atteint son pic au milieu, puis revient exactement à 0
    final envelope = math.sin(vibration * math.pi);

    for (var i = 0; i < _wavePoints.length; i++) {
      final pt = _wavePoints[i];
      var yNorm = pt.dy;

      // Seuls les pics/creux (non nuls) vibrent comme une voix vivante
      if (yNorm != 0.0 && envelope > 0.0001) {
        final phase = i * 0.55;
        final oscillation =
            math.sin(vibration * math.pi * 4.0 + phase) * 0.24 * envelope;
        yNorm = yNorm * (1.0 + oscillation);
      }

      final x = cx + pt.dx * r;
      final y = cy + yNorm * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  void _drawEarcupPair({
    required Canvas canvas,
    required double cx,
    required double offsetX,
    required double width,
    required double top,
    required double bottom,
    required double progress,
    required double slideDistance,
  }) {
    final opacity = progress.clamp(0.0, 1.0);
    final settle = (1.0 - progress).clamp(-0.15, 1.0);
    final dx = slideDistance * settle;
    final height = bottom - top;
    final centerY = (top + bottom) / 2;
    final scaledHeight = math.max(width, height * progress.clamp(0.25, 1.08));
    final rectTop = centerY - scaledHeight / 2;
    final radius = Radius.circular(width / 2);

    final paint = Paint()
      ..color = goldColor.withValues(alpha: opacity)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Écouteur gauche
    final leftRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        cx - offsetX - dx - width / 2,
        rectTop,
        width,
        scaledHeight,
      ),
      radius,
    );
    canvas.drawRRect(leftRect, paint);

    // Écouteur droit
    final rightRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        cx + offsetX + dx - width / 2,
        rectTop,
        width,
        scaledHeight,
      ),
      radius,
    );
    canvas.drawRRect(rightRect, paint);
  }

  @override
  bool shouldRepaint(covariant BkoBrandMarkPainter oldDelegate) {
    return circleScale != oldDelegate.circleScale ||
        circleOpacity != oldDelegate.circleOpacity ||
        waveDrawProgress != oldDelegate.waveDrawProgress ||
        waveVibrationProgress != oldDelegate.waveVibrationProgress ||
        headbandProgress != oldDelegate.headbandProgress ||
        innerEarcupsProgress != oldDelegate.innerEarcupsProgress ||
        outerEarcupsProgress != oldDelegate.outerEarcupsProgress ||
        goldColor != oldDelegate.goldColor ||
        waveColor != oldDelegate.waveColor;
  }
}
