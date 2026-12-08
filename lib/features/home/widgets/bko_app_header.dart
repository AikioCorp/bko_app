import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/theme/bko_theme.dart';
import '../../auth/auth_controller.dart';
import '../../notifications/notification_providers.dart';
import '../../shell/app_shell.dart';

/// En-tête léger : avatar + identité Bamako Podcast à gauche, actions à droite.
class BkoAppHeader extends ConsumerWidget implements PreferredSizeWidget {
  final bool? isCollapsed;
  final Widget? filters;
  const BkoAppHeader({super.key, this.isCollapsed, this.filters});

  @override
  Size get preferredSize => Size.fromHeight(filters == null ? 64 : 116);

  String _resolveName(Map<String, dynamic>? user) {
    final full = user?['fullName']?.toString().trim() ?? '';
    if (full.isNotEmpty) return full;
    final name = user?['name']?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    return user?['username']?.toString().trim() ?? '';
  }

  Widget _buildAvatarFallback(
      String name, Color foregroundColor, Color backgroundColor) {
    return ColoredBox(
      color: backgroundColor,
      child: Center(
        child: name.isEmpty
            ? Icon(IconsaxPlusLinear.user, color: foregroundColor, size: 17)
            : Text(
                name.characters.first.toUpperCase(),
                style: BkoTheme.fontPoppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: foregroundColor,
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    final name = _resolveName(auth.user);
    final avatarUrl = auth.isAuthenticated
        ? ((auth.user?['avatar'] as String?)?.trim() ?? '')
        : '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = BkoTheme.getTextPrimary(context);
    final avatarBg = isDark
        ? BkoTheme.getBgSurfaceElevated(context)
        : BkoTheme.getPrimaryButtonBg(context);
    final avatarBorderColor = isDark
        ? BkoTheme.getBorderStrong(context)
        : (avatarUrl.isNotEmpty
            ? BkoTheme.getBorderStrong(context)
            : BkoTheme.getPrimaryButtonBg(context));
    const avatarFg = BkoTheme.goldAccent;

    return ColoredBox(
      color: BkoTheme.getBgObsidian(context),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 48),
                maximumSize: const Size(44, 48),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: auth.isAuthenticated
                          ? 'Profil et menu'
                          : 'Menu et connexion',
                      onPressed: () {
                        if (!AppShell.openDrawer(context)) {
                          context.push('/login');
                        }
                      },
                      icon: Container(
                        key: const Key('bko_header_avatar'),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: avatarBg,
                          border: Border.all(
                            color: avatarBorderColor,
                            width: 1.5,
                          ),
                        ),
                        child: ClipOval(
                          child: avatarUrl.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: avatarUrl,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) =>
                                      _buildAvatarFallback(
                                          name, avatarFg, avatarBg),
                                )
                              : _buildAvatarFallback(name, avatarFg, avatarBg),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            key: const Key('bko_header_logo'),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: BkoTheme.getBgSurface(context),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: BkoTheme.getBorderSubtle(context),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Image.asset(
                                'assets/brand/app_icon.png',
                                width: 24,
                                height: 24,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const ColoredBox(
                                  color: BkoTheme.goldAccent,
                                  child: Icon(
                                    IconsaxPlusBold.microphone_2,
                                    color: BkoTheme.onBrand,
                                    size: 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Bamako Podcast',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              softWrap: false,
                              style: BkoTheme.fontPoppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButtonTheme(
                      data: IconButtonThemeData(
                        style: IconButton.styleFrom(
                          minimumSize: const Size(40, 48),
                          maximumSize: const Size(40, 48),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Rechercher',
                            onPressed: () => context.go('/explore'),
                            icon: Icon(IconsaxPlusLinear.search_normal_1,
                                color: text, size: 18),
                          ),
                          IconButton(
                            tooltip: 'Téléchargements',
                            onPressed: () => context.push('/downloads'),
                            icon: Icon(IconsaxPlusLinear.document_download,
                                color: text, size: 18),
                          ),
                          IconButton(
                            tooltip: unread > 0
                                ? 'Notifications, $unread non lues'
                                : 'Notifications',
                            onPressed: () => context.push(auth.isAuthenticated
                                ? '/notifications'
                                : '/login'),
                            icon: Badge(
                              isLabelVisible: unread > 0,
                              backgroundColor: BkoTheme.goldAccent,
                              child: Icon(IconsaxPlusLinear.notification,
                                  color: text, size: 18),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (filters != null) ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: filters!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
