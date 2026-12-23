import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../../core/theme/bko_theme.dart';
import '../../../core/widgets/bko_haptics.dart';

const _modeKey = 'episode_playback_mode';
final _preferredMode = FutureProvider<String>((ref) async =>
    (await SharedPreferences.getInstance()).getString(_modeKey) ?? 'AUDIO');

class PlaybackModeControl extends ConsumerWidget {
  const PlaybackModeControl(
      {super.key,
      required this.mode,
      required this.hasAudio,
      required this.hasVideo,
      required this.onSelected,
      this.allowReselect = false,
      this.playing = false});
  final String? mode;
  final bool hasAudio, hasVideo, allowReselect, playing;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferred = ref.watch(_preferredMode).valueOrNull;
    final selected = mode ?? (preferred == 'VIDEO' && hasVideo ? 'VIDEO' : hasAudio ? 'AUDIO' : hasVideo ? 'VIDEO' : null);
    return Column(children: [
      SegmentedButton<String>(
        segments: [
          ButtonSegment(
              value: 'AUDIO',
              enabled: hasAudio,
              label: const Text('Audio'),
              icon: Icon(playing && allowReselect && mode == 'AUDIO'
                  ? IconsaxPlusLinear.pause
                  : IconsaxPlusLinear.headphone)),
          ButtonSegment(
              value: 'VIDEO',
              enabled: hasVideo,
              label: const Text('Vidéo'),
              icon: Icon(playing && allowReselect && mode == 'VIDEO'
                  ? IconsaxPlusLinear.pause
                  : IconsaxPlusLinear.video)),
        ],
        selected: {if (selected != null) selected},
        emptySelectionAllowed: true,
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, 48),
          selectedBackgroundColor: BkoTheme.getPrimaryButtonBg(context),
          selectedForegroundColor: BkoTheme.getPrimaryButtonText(context),
          side: BorderSide(color: BkoTheme.getBorderSubtle(context)),
        ),
        onSelectionChanged: (values) async {
          if (values.isEmpty && !allowReselect) return;
          BkoHaptics.select();
          final choice = values.isEmpty ? selected! : values.first;
          onSelected(choice);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_modeKey, choice);
          if (context.mounted) ref.invalidate(_preferredMode);
        },
      ),
      if (!hasVideo)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Vidéo indisponible',
                style: TextStyle(color: BkoTheme.getTextSecondary(context)))),
    ]);
  }
}
