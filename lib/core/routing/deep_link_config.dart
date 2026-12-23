/// Configuration centralisée des liens profonds (Android App Links, iOS Universal Links,
/// schémas personnalisés) et des URLs canoniques partagées par l'application Bamako Podcast.
class BkoDeepLinks {
  BkoDeepLinks._();

  /// Domaine canonique utilisé pour tous les liens partagés depuis l'app.
  static const String canonicalOrigin = 'https://bamakopodcast.studio';

  /// Domaines HTTPS reconnus comme liens profonds de l'application.
  static const Set<String> supportedHosts = <String>{
    'bamakopodcast.studio',
    'www.bamakopodcast.studio',
  };

  /// Schémas personnalisés reconnus par l'application.
  static const Set<String> supportedCustomSchemes = <String>{
    'bamakopodcast',
    'bko',
  };

  /// Génère le lien de partage canonique pour une émission (podcast).
  static String podcastShareUrl(String podcastSlug) {
    final cleanSlug = podcastSlug.trim();
    if (cleanSlug.isEmpty) {
      return '$canonicalOrigin/explore';
    }
    return '$canonicalOrigin/podcasts/${Uri.encodeComponent(cleanSlug)}';
  }

  /// Génère le lien de partage canonique pour un épisode.
  static String episodeShareUrl({
    required String podcastSlug,
    required String episodeSlug,
  }) {
    final cleanPodcast = podcastSlug.trim();
    final cleanEpisode = episodeSlug.trim();
    if (cleanEpisode.isEmpty) {
      return podcastShareUrl(cleanPodcast);
    }
    if (cleanPodcast.isEmpty) {
      return '$canonicalOrigin/episodes/${Uri.encodeComponent(cleanEpisode)}';
    }
    return '$canonicalOrigin/podcasts/${Uri.encodeComponent(cleanPodcast)}/episodes/${Uri.encodeComponent(cleanEpisode)}';
  }

  /// Génère le lien de partage canonique pour un clip vertical.
  static String clipShareUrl(String clipId) {
    final cleanId = clipId.trim();
    if (cleanId.isEmpty) {
      return '$canonicalOrigin/clips';
    }
    return '$canonicalOrigin/clips?start=${Uri.encodeComponent(cleanId)}';
  }

  /// Résout n'importe quel lien entrant (App Link HTTPS, Universal Link, schéma
  /// `bamakopodcast://` ou `bko://`, ou chemin interne avec alias/slash final)
  /// vers une route GoRouter interne propre.
  static String resolveInternalRoute(Uri uri) {
    String rawPath = uri.path;
    String rawQuery = uri.hasQuery ? uri.query : '';

    final scheme = uri.scheme.toLowerCase();
    if (supportedCustomSchemes.contains(scheme)) {
      // Pour `bamakopodcast://podcasts/mon-show`, le premier segment est dans `uri.host`.
      final host = uri.host.trim();
      final tail = uri.path.trim();
      if (host.isEmpty) {
        rawPath = tail.isEmpty ? '/' : tail;
      } else if (tail.isEmpty || tail == '/') {
        rawPath = '/$host';
      } else {
        rawPath = '/$host${tail.startsWith('/') ? tail : '/$tail'}';
      }
    } else if (scheme == 'http' || scheme == 'https') {
      final host = uri.host.toLowerCase();
      if (!supportedHosts.contains(host)) {
        return '/';
      }
      rawPath = uri.path.isEmpty ? '/' : uri.path;
    }

    // Normaliser le préfixe `/` et supprimer les doubles slashes
    var path = rawPath.trim();
    if (path.isEmpty) {
      path = '/';
    } else {
      if (!path.startsWith('/')) {
        path = '/$path';
      }
      path = path.replaceAll(RegExp(r'/+'), '/');
    }

    // Supprimer le slash final sauf pour la racine `/`
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    // Gestion des passerelles `/app` et `/app/...`
    if (path == '/app') {
      final targetParam = uri.queryParameters['to'] ??
          uri.queryParameters['redirect'] ??
          uri.queryParameters['path'];
      if (targetParam != null && targetParam.trim().isNotEmpty) {
        final nestedUri = Uri.tryParse(targetParam.trim());
        if (nestedUri != null) {
          return resolveInternalRoute(nestedUri);
        }
      }
      return '/';
    }
    if (path.startsWith('/app/')) {
      final stripped = path.substring('/app'.length);
      final nestedUri = Uri.tryParse(
        rawQuery.isNotEmpty ? '$stripped?$rawQuery' : stripped,
      );
      if (nestedUri != null) {
        return resolveInternalRoute(nestedUri);
      }
      return '/';
    }

    // Harmoniser les alias de chemins web & anciens schémas
    if (path == '/podcasts' ||
        path == '/podcast' ||
        path == '/shows' ||
        path == '/episodes' ||
        path == '/episode' ||
        path == '/categories') {
      path = '/explore';
    } else if (path.startsWith('/podcast/')) {
      path = path.replaceFirst('/podcast/', '/podcasts/');
    } else if (path.startsWith('/shows/')) {
      path = path.replaceFirst('/shows/', '/podcasts/');
    } else if (path.startsWith('/episode/')) {
      path = path.replaceFirst('/episode/', '/episodes/');
    } else if (path.startsWith('/categories/')) {
      final categorySlug = path.substring('/categories/'.length);
      if (categorySlug.isEmpty) {
        path = '/explore';
      } else {
        path = '/explore/category/$categorySlug';
      }
    }

    return rawQuery.isNotEmpty ? '$path?$rawQuery' : path;
  }

  /// Fonction `redirect` pour [GoRouter] : retourne la route interne normalisée
  /// uniquement si l'URI entrante doit être réécrite (évite toute boucle infinie).
  static String? resolveGoRouterRedirect(Uri stateUri) {
    final resolved = resolveInternalRoute(stateUri);

    // Si l'URI entrante contient un schéma (ex. https://... ou bamakopodcast://...),
    // on redirige toujours vers la route interne normalisée.
    if (stateUri.hasScheme) {
      return resolved;
    }

    final current = stateUri.hasQuery
        ? '${stateUri.path}?${stateUri.query}'
        : stateUri.path;

    if (resolved != current) {
      return resolved;
    }
    return null;
  }
}
