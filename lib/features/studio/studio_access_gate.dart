import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../auth/auth_controller.dart';
import 'widgets/studio_ui.dart';

final studioAccessProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthenticated || auth.token == null) return {'canAccess': false};
  final data = await BkoApi.get('/me/studio-access', token: auth.token);
  if (data is! Map) throw const FormatException('Réponse Studio invalide');
  return Map<String, dynamic>.from(data);
});

class StudioAccessGate extends ConsumerWidget {
  final Widget child;
  final bool requireProfile;

  const StudioAccessGate({
    super.key,
    required this.child,
    this.requireProfile = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final access = ref.watch(studioAccessProvider);
    final bgObsidian = BkoTheme.getBgObsidian(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return access.when(
      data: (data) {
        if (auth.isAuthenticated &&
            data['canAccess'] == true &&
            (!requireProfile || data['canCreatePodcast'] == true)) {
          return child;
        }

        final isLoggedIn = auth.isAuthenticated;
        return Scaffold(
          backgroundColor: bgObsidian,
          appBar: AppBar(
            backgroundColor: bgObsidian,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: const AppBackButton(),
            actions: const [AppHeaderActions()],
            title: Text(
              'Votre Studio',
              style: BkoTheme.fontPoppins(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: textPri,
              ),
            ),
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
              child: StudioCard(
                padding: const EdgeInsets.all(24),
                radius: 22,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          isLoggedIn
                              ? IconsaxPlusLinear.microphone_2
                              : IconsaxPlusLinear.lock_1,
                          size: 28,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      isLoggedIn
                          ? 'Activez votre profil créateur'
                          : 'Connexion requise',
                      textAlign: TextAlign.center,
                      style: BkoTheme.fontPoppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: textPri,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isLoggedIn
                          ? 'Activez votre Studio pour créer votre émission, importer vos flux et publier vos épisodes.'
                          : 'Connectez-vous pour accéder au Studio et gérer vos émissions.',
                      textAlign: TextAlign.center,
                      style: BkoTheme.fontPoppins(
                        fontSize: 13,
                        color: textSec,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 24),
                    StudioPrimaryButton(
                      label: isLoggedIn ? 'Activer mon Studio' : 'Se connecter',
                      icon: isLoggedIn
                          ? IconsaxPlusLinear.crown_1
                          : IconsaxPlusLinear.login,
                      onTap: () => context.push(
                        isLoggedIn
                            ? '/become-creator'
                            : '/login?redirect=%2Fstudio',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      error: (error, stack) => Scaffold(
        backgroundColor: bgObsidian,
        appBar: AppBar(
          backgroundColor: bgObsidian,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: const AppBackButton(),
          actions: const [AppHeaderActions()],
          title: Text(
            'Votre Studio',
            style: BkoTheme.fontPoppins(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: textPri,
            ),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: StudioCard(
              padding: const EdgeInsets.all(24),
              radius: 22,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: BkoTheme.getError(context).withValues(alpha: 0.14),
                    ),
                    child: Center(
                      child: Icon(
                        IconsaxPlusLinear.warning_2,
                        size: 26,
                        color: BkoTheme.getError(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Impossible de vérifier votre accès.',
                    textAlign: TextAlign.center,
                    style: BkoTheme.fontPoppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textPri,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Vérifiez votre connexion puis réessayez.',
                    textAlign: TextAlign.center,
                    style: BkoTheme.fontPoppins(fontSize: 12.5, color: textSec),
                  ),
                  const SizedBox(height: 20),
                  StudioPrimaryButton(
                    label: 'Réessayer',
                    icon: IconsaxPlusLinear.refresh,
                    onTap: () => ref.invalidate(studioAccessProvider),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      loading: () => Scaffold(
        backgroundColor: bgObsidian,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation(BkoTheme.goldAccent),
              ),
              const SizedBox(height: 14),
              Text(
                'Vérification de votre Studio…',
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: textSec,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
