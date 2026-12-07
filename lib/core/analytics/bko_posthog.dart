import 'package:posthog_flutter/posthog_flutter.dart';

/// Native configuration initializes PostHog on Android/iOS.
/// Analytics failures must never interrupt playback, authentication or tests.
/// Only stable IDs and explicit event metadata belong here; never auth tokens.
class BkoPosthog {
  BkoPosthog._();

  static Future<void> _safe(Future<void> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Missing native plugin, offline device or SDK failure: keep the app usable.
    }
  }

  static Future<void> capture(String event,
          {Map<String, Object>? properties}) =>
      _safe(() => Posthog().capture(eventName: event, properties: properties));

  static Future<void> screen(String name, {Map<String, Object>? properties}) =>
      _safe(() => Posthog().screen(screenName: name, properties: properties));

  static Future<void> identify(String? userId) async {
    if (userId == null || userId.trim().isEmpty) return;
    await _safe(() => Posthog().identify(userId: userId));
  }

  static Future<void> reset() => _safe(() => Posthog().reset());
}
