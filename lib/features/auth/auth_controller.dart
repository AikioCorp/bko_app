import '../../core/analytics/bko_posthog.dart';
import '../../core/local_discovery.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import '../../core/network/bko_api.dart';
import '../../core/network/bko_telemetry.dart';
import '../../core/storage/token_storage.dart';
import '../../core/routing/app_router.dart';
import '../shell/shell_providers.dart';
import '../downloads/download_manager.dart';
import '../../core/services/push_notification_service.dart';

const String _kGoogleWebClientId = String.fromEnvironment(
  'BKO_GOOGLE_WEB_CLIENT_ID',
  defaultValue: '336909810836-pqrofnv72svi1te1uak9beimdbe1r3st.apps.googleusercontent.com',
);
const String _kGoogleIosClientId = String.fromEnvironment(
  'BKO_GOOGLE_IOS_CLIENT_ID',
  defaultValue: '336909810836-mptue6hd4k11mmi2iue5q7nlomnq4aa1.apps.googleusercontent.com',
);

/// État d'authentification.
///
/// Le token d'accès et le refresh token sont persistés de manière chiffrée via [TokenStorage] (FlutterSecureStorage) :
/// restaurés au démarrage (`_restoreSession`), sauvegardés au login, effacés au logout.
class AuthState {
  final bool isAuthenticated;
  final String? token;
  final String? refreshToken;
  final Map<String, dynamic>? user;
  final bool isLoading;
  final String? error;

  const AuthState({
    this.isAuthenticated = false,
    this.token,
    this.refreshToken,
    this.user,
    this.isLoading = false,
    this.error,
  });

  bool get isCreatorOrAdmin {
    final userMap = user;
    if (userMap == null) return false;
    final roles = (userMap['roles'] as List?)?.map((r) => '$r'.toUpperCase()).toList() ?? [];
    return roles.contains('CREATOR') ||
        roles.contains('ADMIN') ||
        roles.contains('SUPER_ADMIN') ||
        userMap['creatorProfile'] != null ||
        userMap['hasStudioAccess'] == true ||
        userMap['isCollaborator'] == true;
  }

  bool get canAccessStudio => isCreatorOrAdmin;
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Ref? _ref;
  static bool _isSuspensionHandled = false;
  static Map<String, dynamic>? lastSuspendedDetails;
  static String? supportToken;

  String get _platformDeviceType {
    if (kIsWeb) return 'WEB';
    if (Platform.isIOS) return 'IOS';
    if (Platform.isAndroid) return 'ANDROID';
    return 'MOBILE';
  }

  String get _platformDeviceName {
    if (kIsWeb) return 'Navigateur Web';
    if (Platform.isIOS) return 'Application iOS (iPhone)';
    if (Platform.isAndroid) return 'Application Android';
    return 'Application Mobile';
  }

  String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  String _sha256ofString(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  static void resetSuspensionHandled() {
    _isSuspensionHandled = false;
  }

  AuthNotifier.withInitialState(super.initialState) : _ref = null;

  AuthNotifier({Ref? ref}) : _ref = ref, super(const AuthState()) {
    BkoApi.tokenRefreshHandler = () async {
      final success = await refreshSession();
      return success ? state.token : null;
    };
    BkoApi.onSessionExpired = () {
      handleSessionExpired();
    };
    BkoApi.onAccountSuspended = (AccountSuspendedException exception) {
      handleAccountSuspended(exception);
    };
    _restoreSession();
  }

  /// Traitement global et immédiat de la suspension de compte
  Future<void> handleAccountSuspended([AccountSuspendedException? exception]) async {
    if (_isSuspensionHandled) return;
    _isSuspensionHandled = true;

    // 1. Fermer la session et effacer les tokens persistés
    await TokenStorage.clear();
    await BkoPosthog.reset();
    await BkoTelemetryService().onUserSwitched(null);
    state = const AuthState();

    // 2. Arrêter la lecture en cours
    if (_ref != null) {
      try {
        await _ref!.read(activeEpisodeProvider.notifier).stopAndClear();
      } catch (_) {}
      // Annuler les transferts en cours
      try {
        _ref!.read(downloadProvider.notifier).cancelAllActiveDownloads();
      } catch (_) {}
    }

    final Map<String, dynamic> extra = {
      'reason': exception?.reason ?? 'Compte suspendu par l\'administration.',
      'isPermanent': exception?.isPermanent ?? true,
      if (exception?.suspendedAt != null)
        'suspendedAt': exception!.suspendedAt!.toIso8601String(),
      if (exception?.suspendedUntil != null)
        'suspendedUntil': exception!.suspendedUntil!.toIso8601String(),
      if (exception?.userId != null) 'userId': exception!.userId,
      if (exception?.email != null) 'email': exception!.email,
      if (exception?.fullName != null) 'fullName': exception!.fullName,
      if (exception?.avatar != null) 'avatar': exception!.avatar,
      if (exception?.supportToken != null) 'supportToken': exception!.supportToken,
    };

    lastSuspendedDetails = extra;
    supportToken = exception?.supportToken;

    try {
      appRouter.go('/suspended', extra: extra);
    } catch (_) {}
  }

  /// Restaure une session persistée au démarrage de l'app et effectue un contrôle serveur réel.
  Future<void> _restoreSession() async {
    final saved = await TokenStorage.load();
    if (saved.token != null) {
      state = AuthState(
        isAuthenticated: true,
        token: saved.token,
        refreshToken: saved.refreshToken,
        user: saved.user,
      );

      await BkoPosthog.identify(saved.user?['id']?.toString());

      // Contrôle réel de validité et de suspension auprès du serveur
      try {
        final me = await BkoApi.get('/me', token: saved.token);
        if (me is Map) {
          state = AuthState(
            isAuthenticated: true,
            token: saved.token,
            refreshToken: saved.refreshToken,
            user: Map<String, dynamic>.from(me),
          );
          PushNotificationService.instance.syncTokenWithBackend(null, authToken: saved.token);
        }
      } on AccountSuspendedException catch (e) {
        await handleAccountSuspended(e);
      } catch (_) {
        // En mode hors-ligne, ne pas bloquer l'accès aux contenus téléchargés
      }
    }
  }

  void clearError() {
    if (state.error != null) {
      state = AuthState(
        isAuthenticated: state.isAuthenticated,
        token: state.token,
        refreshToken: state.refreshToken,
        user: state.user,
        isLoading: state.isLoading,
        error: null,
      );
    }
  }

  Future<({bool ok, String? error, bool isNotVerified, bool onboardingCompleted})> login(
    String identifier,
    String password,
  ) async {
    AuthNotifier.resetSuspensionHandled();
    state = AuthState(
      isLoading: true,
      token: state.token,
      refreshToken: state.refreshToken,
      user: state.user,
    );

    try {
      final data = await BkoApi.post('/auth/login', {
        'identifier': identifier,
        'password': password,
        'deviceType': _platformDeviceType,
        'deviceName': _platformDeviceName,
      });
      if (data is! Map) {
        const err = 'Réponse de connexion invalide du serveur.';
        state = const AuthState(error: err);
        return (ok: false, error: err, isNotVerified: false, onboardingCompleted: false);
      }
      final user = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : null;
      final token = data['accessToken'] as String?;
      final refreshToken = data['refreshToken'] as String?;
      if (token == null || token.isEmpty) {
        const err = 'Connexion incomplète. Réessayez.';
        state = const AuthState(error: err);
        return (ok: false, error: err, isNotVerified: false, onboardingCompleted: false);
      }
      await TokenStorage.save(token, user, refreshToken: refreshToken);
      await BkoPosthog.identify(user?['id']?.toString());
      await BkoTelemetryService().onUserSwitched(user?['id']?.toString());
      state = AuthState(
        isAuthenticated: true,
        token: token,
        refreshToken: refreshToken,
        user: user,
      );
      PushNotificationService.instance.syncTokenWithBackend(null, authToken: token);
      _mergeGuestDiscovery(token, user);
      final onboardingDone = user?['onboardingCompleted'] == true ||
          (user?['recommendationProfile'] is Map &&
              user?['recommendationProfile']['onboardingCompleted'] == true);
      return (ok: true, error: null, isNotVerified: false, onboardingCompleted: onboardingDone);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, isNotVerified: false, onboardingCompleted: false);
    } on ApiException catch (error) {
      final isNotVerified = error.statusCode == 403 ||
          error.message.toLowerCase().contains('non vérifié') ||
          error.message.toLowerCase().contains('otp');
      state = AuthState(error: error.message);
      return (ok: false, error: error.message, isNotVerified: isNotVerified, onboardingCompleted: false);
    } catch (_) {
      const err = 'Impossible de contacter le serveur. Vérifiez votre connexion.';
      state = const AuthState(error: err);
      return (ok: false, error: err, isNotVerified: false, onboardingCompleted: false);
    }
  }

  /// Inscription. Ne connecte PAS l'utilisateur (le compte doit d'abord être
  /// Inscription. Ne connecte PAS l'utilisateur (le compte doit d'abord être
  /// vérifié par OTP). Retourne (ok, message d'erreur éventuel, message de confirmation, code otp de test éventuel).
  Future<({bool ok, String? error, String? message, String? otpCode})> register({
    required String fullName,
    required String email,
    required String password,
    String? phoneNumber,
  }) async {
    try {
      final data = await BkoApi.post('/auth/register', {
        'fullName': fullName,
        'email': email,
        'password': password,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phoneNumber': phoneNumber.trim(),
      });
      final msg = data is Map && data['message'] is String
          ? data['message'] as String
          : 'Un code de vérification a été envoyé à votre adresse e-mail.';
      final code = data is Map
          ? (data['testOtpCode'] ?? data['otpCode'])?.toString()
          : null;
      return (ok: true, error: null, message: msg, otpCode: code);
    } on ApiException catch (error) {
      return (ok: false, error: error.message, message: null, otpCode: null);
    } catch (_) {
      return (
        ok: false,
        error: 'Impossible de contacter le serveur. Vérifiez votre connexion.',
        message: null,
        otpCode: null,
      );
    }
  }

  /// Renvoi d'un code OTP pour un compte non vérifié.
  Future<({bool ok, String? error, String? message, String? otpCode})> resendOtp({
    required String email,
  }) async {
    try {
      final data = await BkoApi.post('/auth/resend-otp', {
        'email': email,
      });
      final msg = data is Map && data['message'] is String
          ? data['message'] as String
          : 'Un nouveau code de vérification a été envoyé.';
      final code = data is Map
          ? (data['testOtpCode'] ?? data['otpCode'])?.toString()
          : null;
      return (ok: true, error: null, message: msg, otpCode: code);
    } on ApiException catch (error) {
      return (ok: false, error: error.message, message: null, otpCode: null);
    } catch (_) {
      return (
        ok: false,
        error: 'Impossible de contacter le serveur.',
        message: null,
        otpCode: null,
      );
    }
  }

  /// Vérification du code OTP reçu après inscription.
  /// En cas de succès : le serveur valide le compte et délivre la session mobile.
  /// Flutter persiste la session et connecte l'utilisateur automatiquement.
  Future<({bool ok, String? error, bool onboardingCompleted})> verifyOtp({
    required String email,
    required String otpCode,
  }) async {
    try {
      final data = await BkoApi.post('/auth/verify-otp', {
        'email': email,
        'otpCode': otpCode.trim(),
        'deviceType': _platformDeviceType,
        'deviceName': _platformDeviceName,
      });

      if (data is Map) {
        final token = data['accessToken'] as String?;
        final refreshToken = data['refreshToken'] as String?;
        final user = data['user'] is Map
            ? Map<String, dynamic>.from(data['user'] as Map)
            : null;

        if (token == null || token.isEmpty || user == null || user['id'] == null) {
          return (ok: false, error: 'Compte vérifié, mais session non reçue. Connectez-vous pour continuer.', onboardingCompleted: false);
        }
        if (token.isNotEmpty) {
          await TokenStorage.save(token, user, refreshToken: refreshToken);
          await BkoPosthog.identify(user['id']?.toString());
          await BkoTelemetryService().onUserSwitched(user['id']?.toString());
          state = AuthState(
            isAuthenticated: true,
            token: token,
            refreshToken: refreshToken,
            user: user,
          );
          PushNotificationService.instance.syncTokenWithBackend(null, authToken: token);
          _mergeGuestDiscovery(token, user);
        }

        final onboardingDone = user['onboardingCompleted'] == true;
        return (ok: true, error: null, onboardingCompleted: onboardingDone);
      }

      return (ok: false, error: 'Réponse de vérification invalide. Réessayez.', onboardingCompleted: false);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } on ApiException catch (error) {
      return (ok: false, error: error.message, onboardingCompleted: false);
    } catch (_) {
      return (
        ok: false,
        error: 'Impossible de contacter le serveur. Vérifiez votre connexion.',
        onboardingCompleted: false,
      );
    }
  }

  /// Demande d'un code OTP pour une connexion instantanée sans mot de passe
  Future<({bool ok, String? error, String? message, String? otpCode})> requestOtpLogin({
    required String identifier,
  }) async {
    try {
      final data = await BkoApi.post('/auth/otp-login/send', {
        'identifier': identifier.trim(),
      });
      final msg = data is Map && data['message'] is String
          ? data['message'] as String
          : 'Un code de connexion a été envoyé.';
      final code = data is Map
          ? (data['testOtpCode'] ?? data['otpCode'])?.toString()
          : null;
      return (ok: true, error: null, message: msg, otpCode: code);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, message: null, otpCode: null);
    } on ApiException catch (error) {
      return (ok: false, error: error.message, message: null, otpCode: null);
    } catch (_) {
      return (
        ok: false,
        error: 'Impossible de contacter le serveur. Vérifiez votre connexion.',
        message: null,
        otpCode: null,
      );
    }
  }

  /// Validation du code OTP pour connexion instantanée sans mot de passe
  Future<({bool ok, String? error, bool onboardingCompleted})> verifyOtpLogin({
    required String identifier,
    required String otpCode,
  }) async {
    try {
      final data = await BkoApi.post('/auth/otp-login/verify', {
        'identifier': identifier.trim(),
        'otpCode': otpCode.trim(),
        'deviceType': _platformDeviceType,
        'deviceName': _platformDeviceName,
      });

      if (data is Map) {
        final token = data['accessToken'] as String?;
        final refreshToken = data['refreshToken'] as String?;
        final user = data['user'] is Map
            ? Map<String, dynamic>.from(data['user'] as Map)
            : null;

        if (token == null || token.isEmpty || user == null || user['id'] == null) {
          return (ok: false, error: 'Connexion réussie mais session invalide.', onboardingCompleted: false);
        }

        await TokenStorage.save(token, user, refreshToken: refreshToken);
        await BkoPosthog.identify(user['id']?.toString());
        state = AuthState(
          isAuthenticated: true,
          token: token,
          refreshToken: refreshToken,
          user: user,
        );
        PushNotificationService.instance.syncTokenWithBackend(null, authToken: token);
        _mergeGuestDiscovery(token, user);

        final onboardingDone = user['onboardingCompleted'] == true;
        return (ok: true, error: null, onboardingCompleted: onboardingDone);
      }
      return (ok: false, error: 'Réponse inattendue du serveur.', onboardingCompleted: false);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } on ApiException catch (error) {
      return (ok: false, error: error.message, onboardingCompleted: false);
    } catch (_) {
      return (
        ok: false,
        error: 'Impossible de contacter le serveur. Vérifiez votre connexion.',
        onboardingCompleted: false,
      );
    }
  }

  Future<void> updateUser(Map<String, dynamic> newUser) async {
    if (state.token != null) {
      final merged = {
        if (state.user != null) ...state.user!,
        ...newUser,
      };
      await TokenStorage.save(state.token!, merged, refreshToken: state.refreshToken);
      state = AuthState(
        isAuthenticated: true,
        token: state.token,
        refreshToken: state.refreshToken,
        user: merged,
      );
    }
  }

  Future<void> fetchMe() async {
    if (state.token != null) {
      try {
        final res = await BkoApi.get('/me', token: state.token);
        final user = res is Map && res['data'] is Map
            ? Map<String, dynamic>.from(res['data'] as Map)
            : (res is Map ? Map<String, dynamic>.from(res) : null);
        if (user != null) {
          await updateUser(user);
        }
      } catch (_) {}
    }
  }

  void _mergeGuestDiscovery(String token, Map<String, dynamic>? user) {
    final userId = user?['id']?.toString() ?? '';
    if (_ref == null || token.isEmpty || userId.isEmpty) return;
    unawaited(
      _ref!.read(localDiscoveryProvider).mergeToAccount(
            token: token,
            userId: userId,
          ),
    );
  }

  void _restoreIdleState() {
    state = AuthState(
      isAuthenticated: state.isAuthenticated,
      token: state.token,
      refreshToken: state.refreshToken,
      user: state.user,
      isLoading: false,
    );
  }

  Future<({bool ok, String? error, bool onboardingCompleted})> _finalizeSocialAuthResponse(
    dynamic data, {
    required String fallbackError,
  }) async {
    if (data is Map) {
      final token = data['accessToken'] as String?;
      final refreshToken = data['refreshToken'] as String?;
      final user = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : null;

      if (token == null || token.isEmpty || user == null || user['id'] == null) {
        state = const AuthState(isAuthenticated: false, error: 'Réponse serveur invalide');
        return (ok: false, error: 'Réponse serveur invalide', onboardingCompleted: false);
      }

      await TokenStorage.save(token, user, refreshToken: refreshToken);
      await BkoPosthog.identify(user['id']?.toString());
      await BkoTelemetryService().onUserSwitched(user['id']?.toString());
      state = AuthState(
        isAuthenticated: true,
        token: token,
        refreshToken: refreshToken,
        user: user,
      );
      PushNotificationService.instance.syncTokenWithBackend(null, authToken: token);
      _mergeGuestDiscovery(token, user);

      final onboardingDone = user['onboardingCompleted'] == true;
      return (ok: true, error: null, onboardingCompleted: onboardingDone);
    }

    state = AuthState(isAuthenticated: false, error: fallbackError);
    return (ok: false, error: fallbackError, onboardingCompleted: false);
  }

  Future<({bool ok, String? error, bool onboardingCompleted})> loginWithGoogle() async {
    state = AuthState(
      isAuthenticated: state.isAuthenticated,
      isLoading: true,
      token: state.token,
      refreshToken: state.refreshToken,
      user: state.user,
    );
    try {
      final googleSignIn = GoogleSignIn.instance;
      await googleSignIn.initialize(
        clientId: (!kIsWeb && Platform.isIOS) ? _kGoogleIosClientId : null,
        serverClientId: _kGoogleWebClientId,
      );

      final GoogleSignInAccount account = await googleSignIn.authenticate();
      final String? idToken = account.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        _restoreIdleState();
        return (ok: false, error: 'Jeton Google introuvable', onboardingCompleted: false);
      }

      final data = await BkoApi.post('/auth/google', {
        'idToken': idToken,
        'deviceType': _platformDeviceType,
        'deviceName': _platformDeviceName,
      });

      return _finalizeSocialAuthResponse(
        data,
        fallbackError: 'Échec de connexion Google',
      );
    } on GoogleSignInException catch (error) {
      final isCanceled = error.code == GoogleSignInExceptionCode.canceled ||
          error.code == GoogleSignInExceptionCode.interrupted;
      final message = isCanceled
          ? 'Connexion Google annulée.'
          : 'La connexion avec Google a échoué. Veuillez réessayer.';
      state = AuthState(isAuthenticated: false, error: message);
      return (ok: false, error: message, onboardingCompleted: false);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } on ApiException catch (error) {
      state = AuthState(isAuthenticated: false, error: error.message);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } catch (_) {
      const message = 'Erreur lors de la connexion Google. Veuillez réessayer.';
      state = const AuthState(isAuthenticated: false, error: message);
      return (ok: false, error: message, onboardingCompleted: false);
    }
  }

  Future<({bool ok, String? error, bool onboardingCompleted})> loginWithApple() async {
    state = AuthState(
      isAuthenticated: state.isAuthenticated,
      isLoading: true,
      token: state.token,
      refreshToken: state.refreshToken,
      user: state.user,
    );
    try {
      final rawNonce = _generateNonce();
      final sha256Nonce = _sha256ofString(rawNonce);

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: sha256Nonce,
      );

      final identityToken = credential.identityToken;
      if (identityToken == null || identityToken.isEmpty) {
        _restoreIdleState();
        return (ok: false, error: 'Jeton Apple introuvable', onboardingCompleted: false);
      }

      final nameParts = [
        credential.givenName?.trim(),
        credential.familyName?.trim(),
      ].whereType<String>().where((part) => part.isNotEmpty).toList();
      final fullName = nameParts.isEmpty ? null : nameParts.join(' ');

      final data = await BkoApi.post('/auth/apple', {
        'identityToken': identityToken,
        if (credential.authorizationCode.isNotEmpty)
          'authorizationCode': credential.authorizationCode,
        if (credential.email != null && credential.email!.trim().isNotEmpty)
          'email': credential.email!.trim(),
        if (fullName != null) 'fullName': fullName,
        'deviceType': _platformDeviceType,
        'deviceName': _platformDeviceName,
      });

      return _finalizeSocialAuthResponse(
        data,
        fallbackError: 'Échec de connexion Apple',
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      final isCanceled = error.code == AuthorizationErrorCode.canceled;
      final message = isCanceled
          ? 'Connexion Apple annulée.'
          : 'La connexion avec Apple a échoué. Veuillez réessayer.';
      state = AuthState(isAuthenticated: false, error: message);
      return (ok: false, error: message, onboardingCompleted: false);
    } on AccountSuspendedException catch (error) {
      await handleAccountSuspended(error);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } on ApiException catch (error) {
      state = AuthState(isAuthenticated: false, error: error.message);
      return (ok: false, error: error.message, onboardingCompleted: false);
    } catch (_) {
      const message = 'Erreur lors de la connexion Apple. Veuillez réessayer.';
      state = const AuthState(isAuthenticated: false, error: message);
      return (ok: false, error: message, onboardingCompleted: false);
    }
  }

  /// Renouvelle le jeton d'accès de manière transparente via le refresh token.
  Future<bool> refreshSession() async {
    final curRefresh = state.refreshToken;
    if (curRefresh == null || curRefresh.isEmpty) {
      return false;
    }

    try {
      final data = await BkoApi.post('/auth/refresh', {
        'refreshToken': curRefresh,
      });

      if (data is Map) {
        final newAccessToken = data['accessToken'] as String?;
        final newRefreshToken = (data['refreshToken'] as String?) ?? curRefresh;
        if (newAccessToken != null && newAccessToken.isNotEmpty) {
          await TokenStorage.save(
            newAccessToken,
            state.user,
            refreshToken: newRefreshToken,
          );
          state = AuthState(
            isAuthenticated: true,
            token: newAccessToken,
            refreshToken: newRefreshToken,
            user: state.user,
          );
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Réinitialise la session locale en cas de session expirée ou révoquée.
  Future<void> handleSessionExpired() async {
    if (state.isAuthenticated || state.token != null) {
      await logout();
    }
  }

  Future<void> logout() async {
    final curToken = state.token;
    try {
      await PushNotificationService.instance.unregisterToken(authToken: curToken);
    } catch (_) {}
    await BkoPosthog.reset();
    await BkoTelemetryService().onUserSwitched(null);
    await TokenStorage.clear();
    state = const AuthState();
  }
}

final authProvider =
    StateNotifierProvider<AuthNotifier, AuthState>((ref) => AuthNotifier(ref: ref));
