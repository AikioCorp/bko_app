import 'dart:async';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../network/bko_api.dart';
import '../routing/app_router.dart';
import '../storage/token_storage.dart';
import '../widgets/bko_notification_toast.dart';
import '../../features/notifications/services/notification_destination_handler.dart';

/// Handler d'arrière-plan obligatoire pour FCM (exécuté dans un isolat séparé).
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint(
    '[PushNotification] Message reçu en arrière-plan : ${message.messageId}',
  );
}

class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  bool _initialized = false;
  bool _listenersAttached = false;
  String? _cachedFcmToken;
  String? _pendingOpenedNotificationId;

  /// Callback notifié lorsqu'un message push arrive au premier plan.
  static VoidCallback? onForegroundMessageReceived;

  /// Callback notifié lorsque l'utilisateur ouvre une notification push (arrière-plan ou bandeau).
  static void Function(String? notificationId)? onNotificationOpened;

  /// Consomme un éventuel identifiant de notification issu d'un démarrage à froid.
  String? consumePendingOpenedNotificationId() {
    final id = _pendingOpenedNotificationId;
    _pendingOpenedNotificationId = null;
    return id;
  }

  /// Clé globale de contexte pour afficher les bannières et naviguer.
  static BuildContext? get _currentContext => rootNavigatorKey.currentContext;

  /// Initialise Firebase et configure les écouteurs de notifications.
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

      final messaging = FirebaseMessaging.instance;

      // En premier plan sur iOS, laisser notre bannière in-app BkoNotificationToast gérer l'affichage
      try {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: false,
          badge: true,
          sound: true,
        );
      } catch (_) {}

      // 1. Gestion du clic qui démarre l'application fermée (Cold Start)
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        final route = extractDestinationFromData(initialMessage.data) ??
            '/notifications';
        final notificationId = extractNotificationIdFromData(initialMessage.data);
        if (notificationId != null) {
          _pendingOpenedNotificationId = notificationId;
          onNotificationOpened?.call(notificationId);
        }
        debugPrint(
          '[PushNotification] Démarrage à froid via notification : $route',
        );
        NotificationDestinationHandler.setPendingDestination(route);
      }

      // 2. Attacher les écouteurs d'événements Firebase (une seule fois)
      if (!_listenersAttached) {
        messaging.onTokenRefresh.listen((newToken) {
          debugPrint('[PushNotification] Token FCM renouvelé.');
          _cachedFcmToken = newToken;
          syncTokenWithBackend(newToken);
        });

        // Réception au premier plan (Foreground)
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          final title = message.notification?.title ??
              message.data['title']?.toString() ??
              'Nouvelle notification';
          final body =
              message.notification?.body ?? message.data['body']?.toString();
          final route = extractDestinationFromData(message.data);
          final type = extractTypeFromData(message.data);
          final notificationId = extractNotificationIdFromData(message.data);

          debugPrint('[PushNotification] Message reçu au premier plan : $title');
          onForegroundMessageReceived?.call();

          final context = _currentContext;
          if (context != null && context.mounted) {
            BkoNotificationToast.show(
              context,
              title: title,
              body: body,
              type: type,
              destination: route ?? '/notifications',
              onOpen: () => onNotificationOpened?.call(notificationId),
            );
          }
        });

        // Clic sur notification lorsque l'application était en arrière-plan
        FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
          final route =
              extractDestinationFromData(message.data) ?? '/notifications';
          final notificationId = extractNotificationIdFromData(message.data);
          debugPrint(
            '[PushNotification] Clic notification arrière-plan : $route',
          );
          onNotificationOpened?.call(notificationId);

          final context = _currentContext;
          if (context != null && context.mounted) {
            NotificationDestinationHandler.navigate(context, route);
          } else {
            NotificationDestinationHandler.setPendingDestination(route);
          }
        });

        _listenersAttached = true;
      }

      // 3. Vérifier les autorisations existantes sans pop-up intempestif
      final settings = await messaging.getNotificationSettings();
      final isAlreadyGranted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;

      if (isAlreadyGranted) {
        final token = await _getFcmTokenSafely(messaging);
        if (token != null) {
          _cachedFcmToken = token;
          await syncTokenWithBackend(token);
        }
      }

      _initialized = true;
    } catch (e) {
      debugPrint(
        '[PushNotification] Initialisation Firebase ignorée ou indisponible : $e',
      );
    }
  }

  /// Déclenche la demande de permission système native (iOS / Android 13+)
  /// et synchronise immédiatement le jeton avec le compte utilisateur connecté.
  Future<bool> requestNativePermission() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      final isGranted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;

      if (isGranted) {
        final fcmToken = await _getFcmTokenSafely(messaging);
        if (fcmToken != null) {
          _cachedFcmToken = fcmToken;
          await syncTokenWithBackend(fcmToken);
        }
      }
      return isGranted;
    } catch (e) {
      debugPrint('[PushNotification] Erreur requestNativePermission : $e');
      return false;
    }
  }

  /// Sur iOS, le jeton APNs peut mettre quelques centaines de millisecondes à arriver
  /// après l'enregistrement distant. Cette méthode attend brièvement sa disponibilité
  /// avant d'appeler `getToken()` afin d'éviter `apns-token-not-set`.
  Future<String?> _getFcmTokenSafely(FirebaseMessaging messaging) async {
    if (Platform.isIOS) {
      String? apnsToken = await messaging.getAPNSToken();
      const retryDelaysMs = [300, 500, 800, 1200];
      for (final delayMs in retryDelaysMs) {
        if (apnsToken != null && apnsToken.isNotEmpty) break;
        await Future<void>.delayed(Duration(milliseconds: delayMs));
        apnsToken = await messaging.getAPNSToken();
      }
      if (apnsToken == null || apnsToken.isEmpty) {
        debugPrint(
          '[PushNotification] Jeton APNs indisponible pour le moment (simulateur ou réseau). En attente de onTokenRefresh.',
        );
        return null;
      }
    }
    return messaging.getToken();
  }

  /// Envoie le token au backend Bamako Podcast pour lier l'appareil au compte connecté.
  Future<bool> syncTokenWithBackend(String? token, {String? authToken}) async {
    var effectiveToken = token ?? _cachedFcmToken;
    if ((effectiveToken == null || effectiveToken.isEmpty) && _initialized) {
      try {
        final messaging = FirebaseMessaging.instance;
        final settings = await messaging.getNotificationSettings();
        final isGranted =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
                settings.authorizationStatus == AuthorizationStatus.provisional;
        if (isGranted) {
          effectiveToken = await _getFcmTokenSafely(messaging);
        }
      } catch (_) {}
    }
    if (effectiveToken == null || effectiveToken.isEmpty) return false;
    _cachedFcmToken = effectiveToken;

    try {
      final tokenToUse = authToken ?? (await TokenStorage.load()).token;
      if (tokenToUse == null || tokenToUse.isEmpty) {
        return false;
      }

      final deviceType = Platform.isIOS ? 'IOS' : 'ANDROID';
      final deviceName = Platform.isIOS ? 'iPhone' : 'Appareil Android';

      final res = await BkoApi.post(
        '/me/push-token',
        {
          'token': effectiveToken,
          'deviceType': deviceType,
          'deviceName': deviceName,
        },
        token: tokenToUse,
      );

      if (res is Map && res['registered'] == true) {
        debugPrint(
          '[PushNotification] Token synchronisé avec succès auprès du serveur.',
        );
        return true;
      } else {
        debugPrint(
          '[PushNotification] Avertissement : serveur a renvoyé ${res?.toString()}',
        );
        return false;
      }
    } catch (e) {
      debugPrint('[PushNotification] Échec synchronisation token : $e');
      return false;
    }
  }

  /// Désassocie le token push du backend lors du logout ou du changement de compte.
  Future<void> unregisterToken({String? authToken}) async {
    final effectiveToken = _cachedFcmToken;
    if (effectiveToken == null) return;

    try {
      final tokenToUse = authToken ?? (await TokenStorage.load()).token;
      if (tokenToUse == null) return;

      await BkoApi.delete(
        '/me/push-token',
        token: tokenToUse,
        body: {'token': effectiveToken},
      );
      debugPrint(
        '[PushNotification] Token désassocié du compte avec succès.',
      );
    } catch (e) {
      debugPrint(
        '[PushNotification] Erreur lors de la désinscription du push token : $e',
      );
    }
  }

  /// Extrait la route interne à ouvrir depuis le payload `data` d'un push FCM.
  static String? extractDestinationFromData(Map<String, dynamic> data) {
    return NotificationDestinationHandler.resolveFromPayload(
      actionUrl: data['actionUrl']?.toString(),
      link: data['link']?.toString(),
      route: data['route']?.toString(),
      url: data['url']?.toString(),
      path: data['path']?.toString(),
      type: extractTypeFromData(data),
      metadata: data,
    );
  }

  static String extractTypeFromData(Map<String, dynamic> data) {
    final raw = data['type'] ?? data['category'] ?? 'GENERIC';
    return raw.toString().trim();
  }

  static String? extractNotificationIdFromData(Map<String, dynamic> data) {
    final raw = data['notificationId'] ?? data['id'];
    final id = raw?.toString().trim();
    return (id != null && id.isNotEmpty) ? id : null;
  }
}
