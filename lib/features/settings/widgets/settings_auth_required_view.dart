import 'dart:async';
import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_header_actions.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../auth/auth_modal.dart';

/// Vue de garde affichée lorsqu'un écran réservé au compte est ouvert sans session active.
/// Propose la connexion/inscription dans le flux modal avec reprise sur place.
class SettingsAuthRequiredView extends StatelessWidget {
  final String screenTitle;
  final String actionTitle;
  final String description;
  final FutureOr<void> Function()? onAuthenticated;

  const SettingsAuthRequiredView({
    super.key,
    required this.screenTitle,
    required this.actionTitle,
    required this.description,
    this.onAuthenticated,
  });

  @override
  Widget build(BuildContext context) {
    final accent = BkoTheme.getAccent(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final surface = BkoTheme.getBgSurface(context);
    final border = BkoTheme.getBorderSubtle(context);

    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      appBar: AppBar(
        actions: const [AppHeaderActions()],
        leading: const AppBackButton(),
        title: Text(
          screenTitle,
          style: BkoTheme.fontLato(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: textPri,
          ),
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      IconsaxPlusLinear.lock,
                      color: accent,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Connexion requise',
                    textAlign: TextAlign.center,
                    style: BkoTheme.fontLato(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: textPri,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: BkoTheme.fontLato(
                      fontSize: 13.5,
                      color: textSec,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        BkoHaptics.light();
                        AuthRequiredModal.show(
                          context,
                          actionTitle: actionTitle,
                          onAuthenticated: onAuthenticated,
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: BkoTheme.getPrimaryButtonBg(context),
                        foregroundColor: BkoTheme.getPrimaryButtonText(context),
                        elevation: 0,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        'Se connecter / Créer un compte',
                        style: BkoTheme.fontLato(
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
        ),
      ),
    );
  }
}
