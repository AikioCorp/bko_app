import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final nativeVideoPipProvider = StateProvider<bool>((ref) => false);

/// Only the hosted player calls this channel. YouTube never reaches it.
class VideoPlatformBridge {
  static const channel = MethodChannel('studio.bamakopodcast.app/video');

  static Future<void> setPlaying(bool playing) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await channel.invokeMethod<void>('setHostedPlayback', playing);
    } on MissingPluginException {
      // Desktop and Flutter widget tests have no native host.
    } on PlatformException catch (error) {
      debugPrint('Video background playback: ${error.code}');
    }
  }
}
