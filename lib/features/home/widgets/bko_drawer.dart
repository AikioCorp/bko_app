import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/services/app_review_service.dart';
import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_haptics.dart';
import '../../auth/auth_controller.dart';
import '../../auth/auth_modal.dart';

/// Menu tiroir (Hamburger Drawer) adaptatif (invité & connecté).
/// - Invité : accès aux réglages locaux/publics + CTA « Se connecter / Créer un compte »,
///   aucun bouton « Se déconnecter » ni accès aux écrans de compte sans connexion.
/// - Connecté : accès complet au profil, compte, préférences, studio/devenir créateur et déconnexion.
/// - Contraste adapté en mode clair & sombre via `BkoTheme.getAccent(context)`.
/// - Zéro ombre, zéro dégradé, cibles tactiles >= 48px.
class BkoDrawer extends ConsumerWidget {
  const BkoDrawer({super.key});

  void _navigateTo(BuildContext context, String path) {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    if (router != null) {
      router.push(path);
    } else {
      appRouter.push(path);
    }
  }

  void _goTo(BuildContext context, String path) {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    if (router != null) {
      router.go(path);
    } else {
      appRouter.go(path);
    }
  }

  void _requireAuthAndNavigate(
    BuildContext context, {
    required String actionTitle,
    required String path,
  }) {
    final hostContext =
        Scaffold.maybeOf(context)?.context ?? rootNavigatorKey.currentContext;
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    if (hostContext != null && hostContext.mounted) {
      AuthRequiredModal.show(
        hostContext,
        actionTitle: actionTitle,
        onAuthenticated: () {
          if (router != null) {
            router.push(path);
          } else {
            appRouter.push(path);
          }
        },
      );
    } else if (router != null) {
      router.push('/login?redirect=${Uri.encodeQueryComponent(path)}');
    } else {
      appRouter.push('/login?redirect=${Uri.encodeQueryComponent(path)}');
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final onErrorColor = Theme.of(context).colorScheme.onError;
    final authNotifier = ref.read(authProvider.notifier);
    final router = GoRouter.maybeOf(context);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        title: Row(
          children: [
            Icon(IconsaxPlusLinear.logout, color: errorColor, size: 22),
            const SizedBox(width: 10),
            Text(
              'Déconnexion',
              style: BkoTheme.fontLato(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: textPri,
              ),
            ),
          ],
        ),
        content: Text(
          'Êtes-vous sûr de vouloir vous déconnecter de votre compte ? Vos favoris et playlists synchronisés restent sauvegardés sur le serveur.',
          style: BkoTheme.fontLato(fontSize: 13, color: textSec, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Annuler',
              style: BkoTheme.fontLato(
                color: textSec,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: errorColor,
              foregroundColor: onErrorColor,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Se déconnecter',
              style: BkoTheme.fontLato(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (context.mounted) {
        Navigator.of(context).maybePop();
      }
      BkoHaptics.medium();
      await authNotifier.logout();
      if (router != null) {
        router.go('/');
      } else if (rootNavigatorKey.currentContext != null) {
        appRouter.go('/');
      }
    }
  }

  String _resolveDisplayName(Map<String, dynamic>? user) {
    final fullName = user?['fullName']?.toString().trim() ?? '';
    if (fullName.isNotEmpty) return fullName;
    final name = user?['name']?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    return 'Auditeur';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final isAuthenticated = auth.isAuthenticated;
    final user = auth.user;
    final displayName = isAuthenticated ? _resolveDisplayName(user) : 'Invité';
    final avatarUrl =
        isAuthenticated ? ((user?['avatar'] as String?)?.trim() ?? '') : '';
    final canAccessStudio = isAuthenticated && auth.canAccessStudio;

    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);

    return Drawer(
      backgroundColor: BkoTheme.getBgObsidian(context),
      elevation: 0,
      child: SafeArea(
        child: Column(
          children: [
            // En-tête : Avatar, Nom affiché, et lien profil ou connexion (cible tactile complète >= 48px)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  BkoHaptics.light();
                  if (isAuthenticated) {
                    _goTo(context, '/profile');
                  } else {
                    _navigateTo(context, '/login');
                  }
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: border)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: surfaceElevated,
                          border: Border.all(color: border, width: 1.5),
                        ),
                        child: ClipOval(
                          child: isAuthenticated
                              ? (avatarUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: avatarUrl,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _buildAvatarInitial(
                                              context, displayName),
                                    )
                                  : _buildAvatarInitial(context, displayName))
                              : Center(
                                  child: Icon(
                                    IconsaxPlusLinear.user,
                                    size: 22,
                                    color: accent,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontLato(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: textPri,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    isAuthenticated
                                        ? 'Voir mon profil'
                                        : 'Se connecter / Créer un compte',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: BkoTheme.fontLato(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  IconsaxPlusLinear.arrow_right_3,
                                  size: 12,
                                  color: accent,
                                ),
                              ],
                            ),
                            if (!isAuthenticated) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Synchronisez vos favoris et abonnements',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BkoTheme.fontLato(
                                  fontSize: 11,
                                  color: textSec,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Entrées de navigation
            Expanded(
              child: ListView(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                children: [
                  if (isAuthenticated)
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.user,
                      label: 'Mon compte',
                      onTap: () => _navigateTo(context, '/account'),
                    ),
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.music_filter,
                    label: 'Préférences d\'écoute',
                    onTap: () => _navigateTo(context, '/settings/playback'),
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.colorfilter,
                    label: 'Apparence',
                    onTap: () => _navigateTo(context, '/settings/appearance'),
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.document_download,
                    label: 'Téléchargements et stockage',
                    onTap: () => _navigateTo(context, '/settings/downloads'),
                  ),
                  if (isAuthenticated) ...[
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.notification_bing,
                      label: 'Préférences de notifications',
                      onTap: () =>
                          _navigateTo(context, '/settings/notifications'),
                    ),
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.shield_security,
                      label: 'Sécurité et appareils',
                      onTap: () => _navigateTo(context, '/settings/security'),
                    ),
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.lock,
                      label: 'Confidentialité et données',
                      onTap: () => _navigateTo(context, '/settings/privacy'),
                    ),
                  ],
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.message_question,
                    label: 'Aide et assistance',
                    onTap: () => _navigateTo(context, '/settings/help'),
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.star_1,
                    label: 'Noter Bamako Podcast',
                    onTap: () {
                      Navigator.of(context).pop();
                      unawaited(
                        ref
                            .read(appReviewServiceProvider)
                            .openStoreListingOrReview(),
                      );
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: IconsaxPlusLinear.info_circle,
                    label: 'À propos',
                    onTap: () => _navigateTo(context, '/settings/about'),
                  ),
                ],
              ),
            ),

            // Actions séparées en bas : Devenir créateur / Mon studio, et Se déconnecter / Se connecter
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: border)),
              ),
              child: Column(
                children: [
                  if (canAccessStudio)
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.microphone_2,
                      label: 'Mon studio créateur',
                      accentColor: accent,
                      onTap: () => _navigateTo(context, '/studio'),
                    )
                  else
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.microphone_2,
                      label: 'Devenir créateur',
                      accentColor: accent,
                      onTap: () {
                        if (isAuthenticated) {
                          _navigateTo(context, '/become-creator');
                        } else {
                          _requireAuthAndNavigate(
                            context,
                            actionTitle: 'devenir créateur',
                            path: '/become-creator',
                          );
                        }
                      },
                    ),
                  if (isAuthenticated)
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.logout,
                      label: 'Se déconnecter',
                      accentColor: Theme.of(context).colorScheme.error,
                      onTap: () => _confirmLogout(context, ref),
                    )
                  else
                    _buildDrawerItem(
                      context: context,
                      icon: IconsaxPlusLinear.login,
                      label: 'Se connecter / Créer un compte',
                      accentColor: textPri,
                      onTap: () => _navigateTo(context, '/login'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatarInitial(BuildContext context, String name) {
    final initial = name.trim().isNotEmpty
        ? name.trim().characters.first.toUpperCase()
        : 'A';
    return Center(
      child: Text(
        initial,
        style: BkoTheme.fontLato(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: BkoTheme.getAccent(context),
        ),
      ),
    );
  }

  Widget _buildDrawerItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? accentColor,
  }) {
    final color = accentColor ?? BkoTheme.getTextPrimary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            BkoHaptics.light();
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(icon, color: color, size: 21),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: BkoTheme.fontLato(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                Icon(
                  IconsaxPlusLinear.arrow_right_3,
                  size: 15,
                  color: color.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
