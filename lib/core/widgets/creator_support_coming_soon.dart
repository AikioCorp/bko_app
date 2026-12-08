import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../theme/bko_theme.dart';
import 'bko_bounceable.dart';
import 'bko_haptics.dart';

/// Panneau « Bientôt disponible » pour le soutien direct aux créateurs.
/// Compatible thème clair, sombre et AMOLED, sans ombre, icônes Iconsax.
class CreatorSupportComingSoonSheet extends StatelessWidget {
  final String? showName;

  const CreatorSupportComingSoonSheet({
    super.key,
    this.showName,
  });

  static Future<void> show(
    BuildContext context, {
    String? showName,
  }) {
    BkoHaptics.select();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreatorSupportComingSoonSheet(showName: showName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgSurface = BkoTheme.getBgSurface(context);
    final bgElevated = BkoTheme.getBgSurfaceElevated(context);
    final borderSub = BkoTheme.getBorderSubtle(context);
    final borderStrong = BkoTheme.getBorderStrong(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final cleanShowName = showName?.trim() ?? '';
    final hasShowName = cleanShowName.isNotEmpty &&
        cleanShowName.toLowerCase() != 'bamako podcast';

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: borderSub),
            left: BorderSide(color: borderSub),
            right: BorderSide(color: borderSub),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).padding.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.14),
                    border: Border.all(color: accent.withValues(alpha: 0.32)),
                  ),
                  child: Center(
                    child: Icon(
                      IconsaxPlusBold.gift,
                      color: accent,
                      size: 28,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    'BIENTÔT DISPONIBLE',
                    style: BkoTheme.fontPoppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                hasShowName
                    ? 'Soutenir « $cleanShowName »'
                    : 'Soutenir un créateur',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: BkoTheme.fontPoppins(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: textPri,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Le soutien direct aux créateurs arrive bientôt sur Bamako Podcast. Vous pourrez très vite encourager vos émissions préférées directement depuis l’application.',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 13.5,
                  color: textSec,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: bgElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderSub),
                ),
                child: Column(
                  children: [
                    _FeaturePoint(
                      icon: IconsaxPlusLinear.flash_1,
                      text:
                          'Un geste simple et rapide depuis chaque émission ou épisode',
                      accent: accent,
                      textColor: textPri,
                    ),
                    const SizedBox(height: 10),
                    _FeaturePoint(
                      icon: IconsaxPlusLinear.heart,
                      text:
                          'Pensé pour aider vos créateurs préférés à produire encore plus',
                      accent: accent,
                      textColor: textPri,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () {
                    BkoHaptics.light();
                    Navigator.of(context).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: BkoTheme.getPrimaryButtonBg(context),
                    foregroundColor: BkoTheme.getPrimaryButtonText(context),
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'J’ai compris',
                    style: BkoTheme.fontPoppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeaturePoint extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color accent;
  final Color textColor;

  const _FeaturePoint({
    required this.icon,
    required this.text,
    required this.accent,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: BkoTheme.fontPoppins(
              fontSize: 12.5,
              color: textColor,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

/// Carte compacte « Soutenir le créateur · Bientôt » à placer sur les fiches
/// émission et épisode.
class CreatorSupportBanner extends StatelessWidget {
  final String? showName;

  const CreatorSupportBanner({
    super.key,
    this.showName,
  });

  @override
  Widget build(BuildContext context) {
    final bgSurface = BkoTheme.getBgSurfaceElevated(context);
    final borderSub = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return Semantics(
      button: true,
      label: 'Soutenir le créateur, bientôt disponible',
      child: BkoBounceable(
        onTap: () => CreatorSupportComingSoonSheet.show(
          context,
          showName: showName,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderSub),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.28)),
                ),
                child: Center(
                  child: Icon(
                    IconsaxPlusLinear.gift,
                    color: accent,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Soutenir le créateur',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontPoppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textPri,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Faire un don direct depuis l’app',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BkoTheme.fontPoppins(
                        fontSize: 11.5,
                        color: textSec,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  'Bientôt',
                  style: BkoTheme.fontPoppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                IconsaxPlusLinear.arrow_right_3,
                color: textSec,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
