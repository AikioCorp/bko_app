import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../../core/theme/bko_theme.dart';
import '../../auth/auth_controller.dart';
import '../../notifications/notification_providers.dart';
import '../../shell/app_shell.dart';

/// En-tête léger : le profil ouvre le menu, les actions restent accessibles.
class BkoAppHeader extends ConsumerWidget implements PreferredSizeWidget {
  final bool? isCollapsed;
  final Widget? filters;
  const BkoAppHeader({super.key, this.isCollapsed, this.filters});

  @override
  Size get preferredSize => Size.fromHeight(filters == null ? 64 : 116);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    final name = auth.user?['fullName']?.toString().trim() ?? '';
    final text = BkoTheme.getTextPrimary(context);
    return ColoredBox(
      color: BkoTheme.getBgObsidian(context),
      child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: IconButtonTheme(
              data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                maximumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              )),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    IconButton(
                        tooltip: auth.isAuthenticated
                            ? 'Profil et menu'
                            : 'Menu et connexion',
                        onPressed: () {
                          if (!AppShell.openDrawer(context)) {
                            context.push('/login');
                          }
                        },
                        icon: CircleAvatar(
                            radius: 16,
                            backgroundColor:
                                BkoTheme.getBgSurfaceElevated(context),
                            child: name.isEmpty
                                ? Icon(IconsaxPlusLinear.user,
                                    color: BkoTheme.getAccent(context),
                                    size: 18)
                                : Text(name.characters.first.toUpperCase(),
                                    style: BkoTheme.fontPoppins(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: BkoTheme.getAccent(context))))),
                    const Spacer(),
                    IconButton(
                        tooltip: 'Rechercher',
                        onPressed: () => context.go('/explore'),
                        icon: Icon(IconsaxPlusLinear.search_normal_1,
                            color: text, size: 18)),
                    IconButton(
                        tooltip: 'Téléchargements',
                        onPressed: () => context.push('/downloads'),
                        icon: Icon(IconsaxPlusLinear.document_download,
                            color: text, size: 18)),
                    IconButton(
                        tooltip: unread > 0
                            ? 'Notifications, $unread non lues'
                            : 'Notifications',
                        onPressed: () => context.push(
                            auth.isAuthenticated ? '/notifications' : '/login'),
                        icon: Badge(
                            isLabelVisible: unread > 0,
                            backgroundColor: BkoTheme.goldAccent,
                            child: Icon(IconsaxPlusLinear.notification,
                                color: text, size: 18))),
                  ]),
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
          )),
    );
  }
}
