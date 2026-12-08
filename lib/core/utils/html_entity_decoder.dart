/// Décode proprement les entités HTML courantes (nommées et numériques)
/// présentes dans les titres d'épisodes et noms d'émissions (ex. flux RSS).
String decodeHtmlEntities(dynamic raw, {String fallback = ''}) {
  if (raw == null) return fallback;
  final input = raw.toString();
  if (input.isEmpty) return fallback;
  if (!input.contains('&')) return input;

  return input.replaceAllMapped(_htmlEntityPattern, (match) {
    final hex = match.group(1);
    if (hex != null) {
      final codePoint = int.tryParse(hex, radix: 16);
      return _decodeCodePoint(codePoint) ?? match.group(0)!;
    }

    final decimal = match.group(2);
    if (decimal != null) {
      final codePoint = int.tryParse(decimal);
      return _decodeCodePoint(codePoint) ?? match.group(0)!;
    }

    final named = match.group(3);
    if (named != null) {
      return _namedEntities[named] ??
          _namedEntities[named.toLowerCase()] ??
          match.group(0)!;
    }

    return match.group(0)!;
  });
}

final RegExp _htmlEntityPattern =
    RegExp(r'&(?:#[xX]([0-9a-fA-F]+)|#(\d+)|([a-zA-Z][a-zA-Z0-9]*));');

String? _decodeCodePoint(int? codePoint) {
  if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
    return null;
  }
  // Ignore UTF-16 surrogate range
  if (codePoint >= 0xD800 && codePoint <= 0xDFFF) {
    return null;
  }
  // Normalize non-breaking space to a regular space for clean wrapping
  if (codePoint == 0x00A0) {
    return ' ';
  }
  return String.fromCharCode(codePoint);
}

const Map<String, String> _namedEntities = {
  'amp': '&',
  'apos': "'",
  'quot': '"',
  'lt': '<',
  'gt': '>',
  'nbsp': ' ',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'laquo': '«',
  'raquo': '»',
  'middot': '·',
  'bull': '•',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'euro': '€',
  'eacute': 'é',
  'Eacute': 'É',
  'egrave': 'è',
  'Egrave': 'È',
  'ecirc': 'ê',
  'Ecirc': 'Ê',
  'euml': 'ë',
  'Euml': 'Ë',
  'agrave': 'à',
  'Agrave': 'À',
  'acirc': 'â',
  'Acirc': 'Â',
  'ccedil': 'ç',
  'Ccedil': 'Ç',
  'ocirc': 'ô',
  'Ocirc': 'Ô',
  'ugrave': 'ù',
  'Ugrave': 'Ù',
  'ucirc': 'û',
  'Ucirc': 'Û',
  'icirc': 'î',
  'Icirc': 'Î',
  'iuml': 'ï',
  'Iuml': 'Ï',
  'oelig': 'œ',
  'OElig': 'Œ',
};
