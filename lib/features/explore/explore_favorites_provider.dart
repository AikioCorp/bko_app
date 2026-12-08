import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistance locale des catégories et langues mises en favori (bouton étoile)
/// dans les pages dédiées Explorer.
class ExploreFavoritesNotifier extends StateNotifier<Set<String>> {
  static const String _prefsKey = 'bko_explore_favorite_collections_v1';

  ExploreFavoritesNotifier() : super(const <String>{}) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefsKey);
      if (saved != null && mounted) {
        state = saved.toSet();
      }
    } catch (_) {}
  }

  bool isFavorite(String key) => state.contains(key);

  Future<void> toggle(String key) async {
    final next = Set<String>.from(state);
    if (!next.add(key)) {
      next.remove(key);
    }
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, next.toList());
    } catch (_) {}
  }
}

final exploreFavoritesProvider =
    StateNotifierProvider<ExploreFavoritesNotifier, Set<String>>((ref) {
  return ExploreFavoritesNotifier();
});
