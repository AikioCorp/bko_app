import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/bko_api.dart';
import '../../core/services/push_notification_service.dart';
import '../auth/auth_controller.dart';

/// Incrémenté à chaque réception de notification push afin que l'écran Notifications
/// ouvert puisse se rafraîchir automatiquement.
final notificationsRefreshTickProvider = StateProvider<int>((ref) => 0);

class UnreadNotificationsNotifier extends StateNotifier<int>
    with WidgetsBindingObserver {
  final Ref ref;
  String? _lastRequestedToken;
  DateTime? _lastFetchTime;
  Timer? _periodicTimer;
  bool _isAppInForeground = true;

  UnreadNotificationsNotifier(this.ref) : super(0) {
    WidgetsBinding.instance.addObserver(this);

    // Écouter les changements de session (connexion, déconnexion, restauration)
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (!next.isAuthenticated || next.token == null) {
        reset();
      } else if (previous?.token != next.token ||
          previous?.isAuthenticated != next.isAuthenticated) {
        fetchCount();
      }
    });

    // Écouter l'arrivée d'un push au premier plan
    PushNotificationService.onForegroundMessageReceived = () {
      if (mounted) {
        fetchCount();
        ref.read(notificationsRefreshTickProvider.notifier).state++;
      }
    };

    // Écouter l'ouverture d'un push depuis l'arrière-plan
    PushNotificationService.onNotificationOpened = (notificationId) {
      if (!mounted) return;
      if (notificationId != null && notificationId.isNotEmpty) {
        _markNotificationReadSilently(notificationId);
      } else {
        fetchCount();
      }
      ref.read(notificationsRefreshTickProvider.notifier).state++;
    };

    // Traiter un éventuel push ouvert à froid avant la création du provider
    final pendingOpenedId =
        PushNotificationService.instance.consumePendingOpenedNotificationId();
    if (pendingOpenedId != null && pendingOpenedId.isNotEmpty) {
      _markNotificationReadSilently(pendingOpenedId);
    }

    // Premier chargement si déjà authentifié
    fetchCount();

    // Démarrer la surveillance périodique sobre
    _setupPeriodicRefresh();
  }

  Future<void> _markNotificationReadSilently(String notificationId) async {
    final token = ref.read(authProvider).token;
    if (token == null || token.isEmpty) return;
    markAsReadLocally(1);
    try {
      await BkoApi.post(
        '/me/notifications/read',
        {'ids': [notificationId]},
        token: token,
      );
    } catch (_) {}
    await fetchCount();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = state == AppLifecycleState.resumed;

    if (_isAppInForeground) {
      final now = DateTime.now();
      if (_lastFetchTime == null ||
          now.difference(_lastFetchTime!).inSeconds > 10) {
        fetchCount();
      }
    }
  }

  void _setupPeriodicRefresh() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    if (WidgetsBinding.instance.runtimeType != WidgetsFlutterBinding) {
      return;
    }
    _periodicTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_isAppInForeground && mounted) {
        final auth = ref.read(authProvider);
        if (auth.isAuthenticated && auth.token != null) {
          fetchCount();
        }
      }
    });
  }

  /// Extrait un compteur non-lu depuis la réponse API (`/me/notifications/unread-count`).
  static int? parseUnreadCount(dynamic res) {
    if (res is num) return res.toInt().clamp(0, 999);
    if (res is Map) {
      final direct = res['unread'] ?? res['unreadCount'] ?? res['count'];
      if (direct is num) return direct.toInt().clamp(0, 999);
      final data = res['data'];
      if (data is Map) {
        final nested =
            data['unread'] ?? data['unreadCount'] ?? data['count'];
        if (nested is num) return nested.toInt().clamp(0, 999);
      }
    }
    return null;
  }

  Future<void> fetchCount() async {
    final auth = ref.read(authProvider);
    final currentToken = auth.token;

    if (!auth.isAuthenticated || currentToken == null || currentToken.isEmpty) {
      if (mounted) state = 0;
      return;
    }

    _lastRequestedToken = currentToken;
    _lastFetchTime = DateTime.now();

    try {
      final res = await BkoApi.get(
        '/me/notifications/unread-count',
        token: currentToken,
      );

      if (!mounted) return;
      final liveAuth = ref.read(authProvider);
      if (liveAuth.token != currentToken ||
          _lastRequestedToken != currentToken) {
        return;
      }

      final count = parseUnreadCount(res);
      if (count != null) {
        state = count;
        return;
      }
    } catch (_) {
      // Conservation discrète de l'état précédent en cas d'erreur réseau temporaire
    }
  }

  /// Réconciliation directe du compteur lorsque la liste des notifications est chargée.
  void setCount(int count) {
    if (mounted) {
      state = count.clamp(0, 999);
      _lastFetchTime = DateTime.now();
    }
  }

  /// Décrémente immédiatement la pastille localement, puis réconcilie avec le serveur.
  void markAsReadLocally([int count = 1]) {
    if (!mounted) return;
    state = (state - count).clamp(0, 999);
  }

  void reset() {
    _lastRequestedToken = null;
    if (mounted) state = 0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _periodicTimer?.cancel();
    PushNotificationService.onForegroundMessageReceived = null;
    PushNotificationService.onNotificationOpened = null;
    super.dispose();
  }
}

final unreadNotificationsProvider =
    StateNotifierProvider<UnreadNotificationsNotifier, int>((ref) {
  return UnreadNotificationsNotifier(ref);
});
