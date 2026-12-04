import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/theme/bko_theme.dart';

/// AVPlayerLayer with AVPictureInPictureController; no WebView is passed here.
class IosHostedVideo extends StatefulWidget {
  final String url;
  final bool playing;
  final Duration position;
  final int seekId;
  final Duration? seekTarget;
  final double speed;
  final void Function(Duration, Duration?)? onProgress;
  final ValueChanged<bool>? onPlaying;
  final ValueChanged<String>? onError;
  final VoidCallback? onEnded;

  const IosHostedVideo(
      {super.key,
      required this.url,
      required this.playing,
      required this.position,
      required this.seekId,
      this.seekTarget,
      required this.speed,
      this.onProgress,
      this.onPlaying,
      this.onError,
      this.onEnded});

  @override
  State<IosHostedVideo> createState() => _IosHostedVideoState();
}

class _IosHostedVideoState extends State<IosHostedVideo> {
  MethodChannel? _channel;

  @override
  void didUpdateWidget(covariant IosHostedVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing ||
        oldWidget.speed != widget.speed) {
      _send('playback', {'playing': widget.playing, 'speed': widget.speed});
    }
    if (oldWidget.seekId != widget.seekId && widget.seekTarget != null) {
      _send('seek', widget.seekTarget!.inMilliseconds);
    }
  }

  Future<void> _send(String method, dynamic arguments) async {
    try {
      await _channel?.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      if (mounted) {
        widget.onError?.call(error.message ?? 'Lecture indisponible');
      }
    } on MissingPluginException {
      // The platform view may already have been disposed.
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _send('dispose', null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        UiKitView(
          viewType: 'studio.bamakopodcast.app/hosted-video',
          creationParamsCodec: const StandardMessageCodec(),
          creationParams: {
            'url': widget.url,
            'playing': widget.playing,
            'position': widget.position.inMilliseconds,
            'speed': widget.speed
          },
          onPlatformViewCreated: (id) {
            _channel =
                MethodChannel('studio.bamakopodcast.app/hosted-video/$id');
            _channel!.setMethodCallHandler((call) async {
              if (!mounted) return;
              if (call.method == 'progress') {
                final data = Map<String, dynamic>.from(call.arguments as Map);
                widget.onProgress?.call(
                    Duration(milliseconds: (data['position'] as num).toInt()),
                    Duration(milliseconds: (data['duration'] as num).toInt()));
              } else if (call.method == 'playing') {
                widget.onPlaying?.call(call.arguments == true);
              } else if (call.method == 'ended') {
                widget.onEnded?.call();
              } else if (call.method == 'error') {
                widget.onError?.call('Impossible de lire cette vidéo.');
              }
            });
            _send(
                'playback', {'playing': widget.playing, 'speed': widget.speed});
          },
        ),
        Positioned(
            top: 0,
            left: 0,
            child: IconButton.filled(
              tooltip: 'Image dans l’image',
              style: IconButton.styleFrom(
                  backgroundColor: BkoTheme.getBgSurfaceElevated(context),
                  foregroundColor: BkoTheme.getTextPrimary(context)),
              icon: const Icon(IconsaxPlusLinear.video_square),
              onPressed: () => _send('pip', null),
            )),
      ]);
}
