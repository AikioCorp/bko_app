/// Publication en français, dans le fuseau local de l'appareil.
/// Une date de publication invalide n'est jamais remplacée par la création.
String formatEpisodePublication(Map episode, {DateTime? now}) {
  final raw = episode['publishedAt'] ?? episode['createdAt'];
  final parsed = raw is DateTime
      ? raw
      : raw is String
          ? DateTime.tryParse(raw.trim())
          : null;
  if (parsed == null) return '';
  // DateTime accepte les débordements (ex. 30 février) : les masquer.
  if (raw is String) {
    final parts = RegExp(
            r'^(\d{4})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2}))?)?')
        .firstMatch(raw.trim());
    if (parts == null) return '';
    final year = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final day = int.parse(parts[3]!);
    final calendar = DateTime(year, month, day);
    if (calendar.year != year ||
        calendar.month != month ||
        calendar.day != day ||
        int.parse(parts[4] ?? '0') > 23 ||
        int.parse(parts[5] ?? '0') > 59 ||
        int.parse(parts[6] ?? '0') > 59) {
      return '';
    }
  }

  final date = parsed.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final yesterday = DateTime(current.year, current.month, current.day - 1);
  final day = DateTime(date.year, date.month, date.day);
  const months = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];
  final String label;
  if (day == today) {
    label = "Aujourd'hui";
  } else if (day == yesterday) {
    label = 'Hier';
  } else {
    final year = date.year == current.year ? '' : ' ${date.year}';
    label = '${date.day} ${months[date.month - 1]}$year';
  }
  return '$label · ${date.hour}h${date.minute.toString().padLeft(2, '0')}';
}
