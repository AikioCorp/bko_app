import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/theme/bko_theme.dart';
import 'auth_controller.dart';
import 'auth_screen.dart';

/// Keeps the originating screen (including sheets, drafts and scroll) mounted.
/// The pending action belongs to this invocation and is discarded on cancel.
class AuthRequiredModal extends StatelessWidget {
  final String actionTitle;

  const AuthRequiredModal({super.key, required this.actionTitle});

  static bool _isOpen = false;

  static Future<bool> show(
    BuildContext context, {
    required String actionTitle,
    FutureOr<void> Function()? onAuthenticated,
  }) async {
    if (_isOpen || !context.mounted) return false;
    _isOpen = true;
    try {
      final tab = await showModalBottomSheet<AuthTab>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        elevation: 0,
        constraints: const BoxConstraints(maxWidth: 560),
        backgroundColor: BkoTheme.getBgSurface(context),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (_) => AuthRequiredModal(actionTitle: actionTitle),
      );
      if (tab == null || !context.mounted) return false;
      // A local navigator contains registration, OTP and onboarding. Closing it
      // reveals the exact original route rather than rebuilding a redirect URL.
      final completed =
          await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(builder: (_) => _AuthFlow(initialTab: tab)),
      );
      if (completed != true || !context.mounted) return false;
      final auth =
          ProviderScope.containerOf(context, listen: false).read(authProvider);
      if (!auth.isAuthenticated ||
          auth.token == null ||
          auth.user?['isSuspended'] == true) {
        return false;
      }
      _isOpen = false;
      await onAuthenticated?.call();
      return true;
    } finally {
      _isOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = BkoTheme.getAccent(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: BkoTheme.getBorderStrong(context),
                borderRadius: BorderRadius.circular(4),
              )),
          const SizedBox(height: 24),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            builder: (_, value, child) => Opacity(
                opacity: value,
                child: Transform.translate(
                    offset: Offset(0, 12 * (1 - value)), child: child)),
            child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle),
                child: Icon(IconsaxPlusLinear.lock, color: accent, size: 30)),
          ),
          const SizedBox(height: 20),
          Text('Gardez le fil',
              textAlign: TextAlign.center,
              style: BkoTheme.fontLato(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: BkoTheme.getTextPrimary(context))),
          const SizedBox(height: 12),
          Text('Connectez-vous pour $actionTitle.',
              textAlign: TextAlign.center,
              style: BkoTheme.fontLato(
                  fontSize: 16,
                  height: 1.5,
                  color: BkoTheme.getTextPrimary(context))),
          const SizedBox(height: 8),
          Text('Après la connexion, votre action reprend ici automatiquement.',
              textAlign: TextAlign.center,
              style: BkoTheme.fontLato(
                  fontSize: 14,
                  height: 1.5,
                  color: BkoTheme.getTextSecondary(context))),
          const SizedBox(height: 28),
          SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, AuthTab.login),
                  style: ElevatedButton.styleFrom(
                      elevation: 0,
                      backgroundColor: BkoTheme.getPrimaryButtonBg(context),
                      foregroundColor: BkoTheme.getPrimaryButtonText(context),
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16))),
                  child: const Text('Se connecter'))),
          const SizedBox(height: 12),
          SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, AuthTab.register),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: BkoTheme.getTextPrimary(context),
                      side:
                          BorderSide(color: BkoTheme.getBorderStrong(context)),
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16))),
                  child: const Text('Créer un compte'))),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Plus tard',
                  style: TextStyle(color: BkoTheme.getTextSecondary(context)))),
        ]),
      ),
    );
  }
}

class _AuthFlow extends StatefulWidget {
  final AuthTab initialTab;
  const _AuthFlow({required this.initialTab});

  @override
  State<_AuthFlow> createState() => _AuthFlowState();
}

class _AuthFlowState extends State<_AuthFlow> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final handled = await _navigatorKey.currentState!.maybePop();
          if (!handled && context.mounted) Navigator.of(context).pop(false);
        },
        child: Navigator(
          key: _navigatorKey,
          onGenerateRoute: (_) => MaterialPageRoute(
            builder: (_) => AuthScreen(
                initialTab: widget.initialTab,
                onCancelled: () => Navigator.of(context).pop(false),
                onAuthenticated: () => Navigator.of(context).pop(true)),
          ),
        ),
      );
}
