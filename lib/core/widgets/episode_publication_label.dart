import 'package:flutter/material.dart';
import '../theme/bko_theme.dart';
import '../utils/episode_publication_formatter.dart';

class EpisodePublicationLabel extends StatelessWidget {
  const EpisodePublicationLabel({super.key, required this.episode});

  final Map episode;

  @override
  Widget build(BuildContext context) {
    final label = formatEpisodePublication(episode);
    if (label.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        label,
        semanticsLabel: 'Publié : $label',
        style: BkoTheme.fontLato(
          fontSize: 11,
          color: BkoTheme.getTextSecondary(context),
        ),
      ),
    );
  }
}
