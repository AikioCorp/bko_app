import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../../core/widgets/equalizer_loader.dart';
import '../../core/widgets/notification_permission_primer.dart';
import '../auth/auth_controller.dart';

class UserTasteOnboardingScreen extends ConsumerStatefulWidget {
  final bool isEditing;
  final VoidCallback? onCompleted;
  final String? redirect;

  const UserTasteOnboardingScreen({
    super.key,
    this.isEditing = false,
    this.redirect,
    this.onCompleted,
  });

  @override
  ConsumerState<UserTasteOnboardingScreen> createState() =>
      _UserTasteOnboardingScreenState();
}

class _UserTasteOnboardingScreenState
    extends ConsumerState<UserTasteOnboardingScreen> {
  int _currentStep = 0; // 0: Langues, 1: Centres d'intérêt, 2: Émissions
  bool _isLoadingData = true;
  bool _isSubmitting = false;
  bool _referentialsReady = false;
  String? _errorMessage;

  // Données référentielles
  List<Map<String, dynamic>> _languages = [];
  List<Map<String, dynamic>> _topics = [];
  List<Map<String, dynamic>> _podcasts = [];

  // Sélections utilisateur
  final Set<String> _selectedLanguageCodes = {};
  final Set<String> _selectedTopicIds = {};
  final Set<String> _selectedPodcastIds = {};
  String _podcastSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadReferentials();
  }

  List<Map<String, dynamic>> _referentialList(dynamic value) {
    final items = value is List
        ? value
        : value is Map && value['data'] is List
            ? value['data'] as List
            : throw const FormatException('Référentiel invalide');
    return items.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }
  Future<void> _loadReferentials() async {
    setState(() {
      _isLoadingData = true;
      _referentialsReady = false;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        BkoApi.get('/languages?hasContent=true'),
        BkoApi.get('/topics?hasContent=true'),
        BkoApi.get('/podcasts?limit=25&hasContent=true'),
      ]);
      if (!mounted) return;
      // Conserver uniquement les langues ayant des podcasts
      _languages = _referentialList(results[0]).where((item) {
        final count = item['_count'];
        if (count is Map) {
          final primary = (count['primaryPodcasts'] as num?)?.toInt() ?? 0;
          final pods = (count['podcasts'] as num?)?.toInt() ?? 0;
          return (primary + pods) > 0;
        }
        return true;
      }).toList();

      // Conserver uniquement les sujets ayant des podcasts ou des épisodes
      _topics = _referentialList(results[1]).where((item) {
        final count = item['_count'];
        if (count is Map) {
          final podcasts = (count['podcasts'] as num?)?.toInt() ?? 0;
          final episodes = (count['episodes'] as num?)?.toInt() ?? 0;
          return (podcasts + episodes) > 0;
        }
        return true;
      }).toList();

      // Conserver uniquement les podcasts ayant des épisodes publiés
      _podcasts = _referentialList(results[2]).where((p) {
        final count = p['_count'];
        if (count is Map) {
          final episodes = (count['episodes'] as num?)?.toInt() ?? 0;
          return episodes > 0;
        }
        final episodesList = p['episodes'];
        if (episodesList is List) {
          return episodesList.isNotEmpty;
        }
        return true;
      }).toList();

      _selectedLanguageCodes.retainAll(_languages.map((item) => item['code'].toString()));
      _selectedTopicIds.retainAll(_topics.map((item) => item['id'].toString()));
      _selectedPodcastIds.retainAll(_podcasts.map((item) => item['id'].toString()));

      // Pré-sélectionner la langue de l'appareil par défaut (hors mode édition)
      if (!widget.isEditing && _selectedLanguageCodes.isEmpty && _languages.isNotEmpty) {
        final deviceLang =
            WidgetsBinding.instance.platformDispatcher.locale.languageCode.toLowerCase();
        Map<String, dynamic>? match;
        for (final lang in _languages) {
          if (lang['code']?.toString().toLowerCase() == deviceLang) {
            match = lang;
            break;
          }
        }
        match ??= _languages.cast<Map<String, dynamic>?>().firstWhere(
              (l) => l?['code']?.toString().toLowerCase() == 'fr',
              orElse: () => null,
            );
        if (match != null && match['code'] != null) {
          _selectedLanguageCodes.add(match['code'].toString());
        }
      }
      // Si mode édition, charger les préférences existantes de l'utilisateur
      if (widget.isEditing) {
        final auth = ref.read(authProvider);
        if (auth.token != null) {
          try {
            final me = await BkoApi.get('/me', token: auth.token);
            if (me is Map) {
              if (me['languagePreferences'] is List) {
                final lp = me['languagePreferences'] as List;
                _selectedLanguageCodes.clear();
                for (final item in lp) {
                  if (item is Map && item['languageCode'] != null) {
                    _selectedLanguageCodes.add(item['languageCode'].toString());
                  }
                }
              }
              if (me['topicPreferences'] is List) {
                final tp = me['topicPreferences'] as List;
                _selectedTopicIds.clear();
                for (final item in tp) {
                  if (item is Map && item['topicId'] != null) {
                    _selectedTopicIds.add(item['topicId'].toString());
                  }
                }
              }
            }
          } catch (_) {
            rethrow;
          }
        } else {
          throw const ApiException('Connectez-vous pour modifier vos préférences.', statusCode: 401);
        }
      }
      _referentialsReady = true;
    } catch (e) {
      if (!mounted) return;
      _errorMessage = 'Impossible de charger les langues et les thèmes depuis le serveur. Réessayez.';
    } finally {
      if (mounted) {
        setState(() => _isLoadingData = false);
      }
    }
  }

  void _nextStep() {
    BkoHaptics.light();
    if (_currentStep < 2) {
      setState(() => _currentStep++);
    } else {
      _complete();
    }
  }

  void _previousStep() {
    BkoHaptics.light();
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else if (widget.isEditing) {
      context.pop();
    }
  }

  Future<void> _complete() async {
    if (!_referentialsReady) {
      setState(() => _errorMessage = 'Rechargez les langues et les thèmes avant d\'enregistrer.');
      return;
    }
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final auth = ref.read(authProvider);
      if (!auth.isAuthenticated || auth.token == null || auth.token!.isEmpty) {
        throw const ApiException('Connectez-vous pour enregistrer vos préférences.', statusCode: 401);
      }
      await BkoApi.post('/recommendations/onboarding', {
        'languageCodes': _selectedLanguageCodes.toList(),
        'topicIds': _selectedTopicIds.toList(),
        'podcastIds': _selectedPodcastIds.toList(),
      }, token: auth.token);

      // Recharger complètement le profil canonique avec les vraies préférences
      await ref.read(authProvider.notifier).fetchMe();

      if (!mounted) return;
      if (widget.isEditing) {
        BkoToast.showSuccess(
          context,
          title: 'Préférences enregistrées',
          message: 'Vos recommandations ont été actualisées.',
        );
        context.pop();
      } else {
        await NotificationPermissionPrimer.show(context);
        if (!mounted) return;
        if (widget.onCompleted != null) {
          widget.onCompleted!();
          return;
        }
        final target = (widget.redirect != null &&
                widget.redirect!.isNotEmpty &&
                widget.redirect != '/login' &&
                widget.redirect != '/taste-onboarding')
            ? widget.redirect!
            : '/';
        context.go(target);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e is ApiException
            ? (e.statusCode == 401
                ? 'Votre session a expiré. Reconnectez-vous pour enregistrer vos préférences.'
                : e.message)
            : 'Impossible d\'enregistrer vos préférences. Réessayez.';
      });
    }
  }

  Future<void> _skip() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final auth = ref.read(authProvider);
      if (auth.isAuthenticated && auth.token != null && auth.token!.isNotEmpty) {
        try {
          await BkoApi.post('/recommendations/onboarding/state', {
            'state': 'DISMISSED',
          }, token: auth.token);
        } catch (_) {}
        await ref.read(authProvider.notifier).fetchMe();
      }

      if (!mounted) return;
      if (widget.isEditing) {
        context.pop();
      } else {
        if (widget.onCompleted != null) {
          widget.onCompleted!();
          return;
        }
        final target = (widget.redirect != null &&
                widget.redirect!.isNotEmpty &&
                widget.redirect != '/login' &&
                widget.redirect != '/taste-onboarding')
            ? widget.redirect!
            : '/';
        context.go(target);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      appBar: AppBar(
        backgroundColor: BkoTheme.getBgObsidian(context),
        elevation: 0,
        leading: _currentStep > 0 || widget.isEditing
            ? IconButton(
                icon: Icon(
                  IconsaxPlusLinear.arrow_left_1,
                  color: BkoTheme.getTextSecondary(context),
                  size: 22,
                ),
                onPressed: _previousStep,
              )
            : null,
        title: Text(
          widget.isEditing ? 'Préférences d\'écoute' : 'Personnalisation',
          style: BkoTheme.fontPoppins(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: BkoTheme.getTextPrimary(context),
          ),
        ),
        centerTitle: true,
        actions: [
          if (!widget.isEditing)
            TextButton(
              onPressed: _isSubmitting ? null : _skip,
              child: Text(
                'Plus tard',
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: BkoTheme.getTextMuted(context),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _isLoadingData
            ? const Center(
                child: EqualizerLoader(size: 24, color: BkoTheme.goldAccent),
              )
            : Column(
                children: [
                  // Step Indicator
                  if (!widget.isEditing) _buildStepProgress(),

                  // Error banner if any
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).colorScheme.errorContainer),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: BkoTheme.fontPoppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: BkoTheme.getError(context),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),

                  if (_errorMessage != null)
                    TextButton(
                      onPressed: _isSubmitting ? null : _loadReferentials,
                      child: const Text('Recharger les langues et les thèmes'),
                    ),

                  // Step Content
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: _buildCurrentStepContent(),
                    ),
                  ),

                  // Bottom Action Bar
                  _buildBottomBar(),
                ],
              ),
      ),
    );
  }

  Widget _buildStepProgress() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: List.generate(3, (index) {
              final isActive = index <= _currentStep;
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(right: index < 2 ? 8 : 0),
                  height: 4,
                  decoration: BoxDecoration(
                    color: isActive ? BkoTheme.goldAccent : BkoTheme.getBorderSubtle(context),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Text(
            'Étape ${_currentStep + 1} sur 3',
            style: BkoTheme.fontPoppins(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: BkoTheme.getTextMuted(context),
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentStepContent() {
    switch (_currentStep) {
      case 0:
        return _buildLanguagesStep();
      case 1:
        return _buildTopicsStep();
      case 2:
      default:
        return _buildPodcastsStep();
    }
  }

  // --- ÉTAPE 1 : LANGUES D'ÉCOUTE ---
  Widget _buildLanguagesStep() {
    return SingleChildScrollView(
      key: const ValueKey('step_languages'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Quelles langues écoutez-vous ?',
            style: BkoTheme.fontPoppins(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: BkoTheme.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Sélectionnez une ou plusieurs langues pour que nous puissions adapter les épisodes à vos préférences.',
            style: BkoTheme.fontPoppins(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.45,
              color: BkoTheme.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 24),
          if (_languages.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: BkoTheme.getBorderSubtle(context)),
              ),
              child: Text(
                'Aucune langue avec du contenu disponible pour le moment.',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  color: BkoTheme.getTextMuted(context),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _languages.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final lang = _languages[index];
              final code = lang['code']?.toString() ?? '';
              final name = lang['name']?.toString() ?? code;
              final nativeName = lang['nativeName']?.toString();
              final isSelected = _selectedLanguageCodes.contains(code);

              return BkoBounceable(
                onTap: () {
                  BkoHaptics.light();
                  setState(() {
                    if (isSelected) {
                      if (_selectedLanguageCodes.length > 1) {
                        _selectedLanguageCodes.remove(code);
                      }
                    } else {
                      _selectedLanguageCodes.add(code);
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  decoration: BoxDecoration(
                    color: isSelected ? BkoTheme.getBgSurface(context) : BkoTheme.getBgSurface(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? BkoTheme.goldAccent : BkoTheme.getBorderSubtle(context),
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isSelected ? BkoTheme.goldAccent : BkoTheme.getBgSurface(context),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          code.toUpperCase(),
                          style: BkoTheme.fontPoppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.black : BkoTheme.getTextSecondary(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: BkoTheme.fontPoppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: BkoTheme.getTextPrimary(context),
                              ),
                            ),
                            if (nativeName != null && nativeName != name)
                              Text(
                                nativeName,
                                style: BkoTheme.fontPoppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: BkoTheme.getTextMuted(context),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        isSelected
                            ? IconsaxPlusBold.tick_circle
                            : IconsaxPlusLinear.add_circle,
                        color: isSelected ? BkoTheme.goldAccent : BkoTheme.getTextMuted(context),
                        size: 22,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // --- ÉTAPE 2 : CENTRES D'INTÉRÊT ---
  Widget _buildTopicsStep() {
    return SingleChildScrollView(
      key: const ValueKey('step_topics'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Vos centres d\'intérêt',
            style: BkoTheme.fontPoppins(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: BkoTheme.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Choisissez les thèmes qui vous passionnent. Nous vous conseillons d\'en choisir au moins 3 pour personnaliser votre découverte.',
            style: BkoTheme.fontPoppins(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.45,
              color: BkoTheme.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 20),
          if (_topics.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: BkoTheme.getBorderSubtle(context)),
              ),
              child: Text(
                'Aucun centre d\'intérêt avec du contenu disponible pour le moment.',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  color: BkoTheme.getTextMuted(context),
                ),
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _topics.map((topic) {
              final id = topic['id']?.toString() ?? topic['slug']?.toString() ?? '';
              final name = topic['name']?.toString() ?? 'Sujet';
              final isSelected = _selectedTopicIds.contains(id);

              return BkoBounceable(
                onTap: () {
                  BkoHaptics.light();
                  setState(() {
                    if (isSelected) {
                      _selectedTopicIds.remove(id);
                    } else {
                      _selectedTopicIds.add(id);
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? BkoTheme.getBgSurface(context) : BkoTheme.getBgSurface(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? BkoTheme.goldAccent : BkoTheme.getBorderSubtle(context),
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isSelected ? IconsaxPlusBold.tick_circle : IconsaxPlusBold.hashtag,
                        size: 15,
                        color: isSelected ? BkoTheme.goldAccent : BkoTheme.getTextMuted(context),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        name,
                        style: BkoTheme.fontPoppins(
                          fontSize: 13,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? BkoTheme.getTextPrimary(context) : BkoTheme.getTextSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // --- CLASSEMENT DYNAMIQUE DES ÉMISSIONS SELON LANGUES, THÈMES ET RECHERCHE ---
  List<({Map<String, dynamic> podcast, String? matchBadge})> _rankedPodcasts() {
    final langSet = _selectedLanguageCodes.map((e) => e.toLowerCase()).toSet();
    final selectedTopics = _topics
        .where((t) => _selectedTopicIds.contains(t['id']?.toString()))
        .map((t) => (
              id: t['id']?.toString() ?? '',
              name: t['name']?.toString() ?? '',
              lower: (t['name']?.toString() ?? '').toLowerCase(),
            ))
        .toList();
    final q = _podcastSearchQuery.trim().toLowerCase();

    final scored = <({Map<String, dynamic> podcast, int score, int pop, String? matchBadge})>[];

    for (final p in _podcasts) {
      if (q.isNotEmpty) {
        final hay =
            '${p['name'] ?? ''} ${p['title'] ?? ''} ${p['description'] ?? ''}'.toLowerCase();
        if (!hay.contains(q)) continue;
      }

      final primaryLang =
          (p['primaryLanguageCode'] ?? p['primaryLanguage']?['code'] ?? '')
              .toString()
              .toLowerCase();
      final langMatch = langSet.isNotEmpty && primaryLang.isNotEmpty && langSet.contains(primaryLang);

      final pTopicIds = <String>{};
      final pTopicWords = StringBuffer()
        ..write((p['name'] ?? '').toString().toLowerCase())
        ..write(' ')
        ..write((p['description'] ?? '').toString().toLowerCase());

      if (p['topics'] is List) {
        for (final item in (p['topics'] as List)) {
          if (item is Map) {
            final tid = (item['topicId'] ?? item['topic']?['id'] ?? item['id'])?.toString();
            if (tid != null) pTopicIds.add(tid);
            final tname = (item['topic']?['name'] ?? item['name'])?.toString();
            if (tname != null) pTopicWords.write(' ${tname.toLowerCase()}');
          }
        }
      }
      if (p['categories'] is List) {
        for (final item in (p['categories'] as List)) {
          if (item is Map) {
            final cid = (item['categoryId'] ?? item['category']?['id'] ?? item['id'])?.toString();
            if (cid != null) pTopicIds.add(cid);
            final cname = (item['category']?['name'] ?? item['name'])?.toString();
            if (cname != null) pTopicWords.write(' ${cname.toLowerCase()}');
          }
        }
      }

      final textHay = pTopicWords.toString();
      String? matchedTopicName;
      for (final t in selectedTopics) {
        if (pTopicIds.contains(t.id) || (t.lower.length >= 3 && textHay.contains(t.lower))) {
          matchedTopicName = t.name;
          break;
        }
      }

      int score = 0;
      if (langMatch) score += 3;
      if (matchedTopicName != null) score += 4;
      final followers = (p['_count']?['followers'] as num?)?.toInt() ?? 0;
      final episodes = (p['_count']?['episodes'] as num?)?.toInt() ?? 0;
      final pop = followers * 2 + episodes;

      String? badge = matchedTopicName;
      if (badge == null && langMatch) {
        badge = p['primaryLanguage']?['name']?.toString();
      }

      scored.add((podcast: p, score: score, pop: pop, matchBadge: badge));
    }

    scored.sort((a, b) {
      final s = b.score.compareTo(a.score);
      return s != 0 ? s : b.pop.compareTo(a.pop);
    });

    return scored.map((e) => (podcast: e.podcast, matchBadge: e.matchBadge)).toList();
  }

  // --- ÉTAPE 3 : ÉMISSIONS À SUIVRE ---
  Widget _buildPodcastsStep() {
    final ranked = _rankedPodcasts();
    return SingleChildScrollView(
      key: const ValueKey('step_podcasts'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _selectedTopicIds.isNotEmpty || _selectedLanguageCodes.isNotEmpty
                ? 'Émissions sélectionnées pour vous'
                : 'Émissions recommandées',
            style: BkoTheme.fontPoppins(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: BkoTheme.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Classées selon vos langues et centres d\'intérêt. Suivez vos premières émissions pour les retrouver dans votre flux.',
            style: BkoTheme.fontPoppins(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.45,
              color: BkoTheme.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: (v) => setState(() => _podcastSearchQuery = v),
            style: BkoTheme.fontPoppins(
              fontSize: 13,
              color: BkoTheme.getTextPrimary(context),
            ),
            decoration: InputDecoration(
              hintText: 'Rechercher une émission...',
              hintStyle: BkoTheme.fontPoppins(
                fontSize: 13,
                color: BkoTheme.getTextMuted(context),
              ),
              prefixIcon: Icon(
                IconsaxPlusLinear.search_normal_1,
                size: 18,
                color: BkoTheme.getTextMuted(context),
              ),
              filled: true,
              fillColor: BkoTheme.getBgSurface(context),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: BkoTheme.getBorderSubtle(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: BkoTheme.getBorderSubtle(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: BkoTheme.goldAccent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (ranked.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: BkoTheme.getBgSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: BkoTheme.getBorderSubtle(context)),
              ),
              child: Text(
                _podcastSearchQuery.trim().isNotEmpty
                    ? 'Aucune émission ne correspond à votre recherche.'
                    : 'Aucune émission avec des épisodes disponible pour le moment. Vous pourrez suivre des émissions depuis l\'accueil à tout moment.',
                textAlign: TextAlign.center,
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  color: BkoTheme.getTextMuted(context),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: ranked.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final p = ranked[index].podcast;
                final matchBadge = ranked[index].matchBadge;
                final id = p['id']?.toString() ?? '';
                final name = p['name']?.toString() ?? 'Émission';
                final desc = p['description']?.toString() ?? '';
                final cover = BkoApi.sanitizeMediaUrl(
                    p['cover'] ?? p['coverUrl'] ?? p['imageUrl']);
                final isFollowed = _selectedPodcastIds.contains(id);
                final epCount = ((p['_count']?['episodes'] as num?)?.toInt()) ??
                    (p['episodes'] is List ? (p['episodes'] as List).length : null);

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BkoTheme.getBgSurface(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isFollowed ? BkoTheme.goldAccent.withValues(alpha: 0.5) : BkoTheme.getBorderSubtle(context),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Cover
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 52,
                          height: 52,
                          color: BkoTheme.getBgSurface(context),
                          child: cover != null && cover.isNotEmpty
                              ? Image.network(
                                  cover,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(
                                    IconsaxPlusBold.microphone_2,
                                    color: BkoTheme.getAccent(context),
                                    size: 24,
                                  ),
                                )
                              : Icon(
                                  IconsaxPlusBold.microphone_2,
                                  color: BkoTheme.getAccent(context),
                                  size: 24,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Details
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BkoTheme.fontPoppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: BkoTheme.getTextPrimary(context),
                              ),
                            ),
                            if (matchBadge != null && matchBadge.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: BkoTheme.goldAccent.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  matchBadge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: BkoTheme.getAccent(context),
                                  ),
                                ),
                              ),
                            ],
                            if (epCount != null && epCount > 0) ...[
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Icon(IconsaxPlusLinear.play, size: 10, color: BkoTheme.getAccent(context)),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$epCount ${epCount > 1 ? 'épisodes' : 'épisode'}',
                                    style: BkoTheme.fontPoppins(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: BkoTheme.getAccent(context),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (desc.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                desc,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: BkoTheme.fontPoppins(
                                  fontSize: 11.5,
                                  color: BkoTheme.getTextMuted(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Follow toggle button
                      BkoBounceable(
                        onTap: () {
                          BkoHaptics.light();
                          setState(() {
                            if (isFollowed) {
                              _selectedPodcastIds.remove(id);
                            } else {
                              _selectedPodcastIds.add(id);
                            }
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: isFollowed ? BkoTheme.goldAccent : BkoTheme.getBgSurface(context),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isFollowed ? BkoTheme.goldAccent : BkoTheme.getBorderSubtle(context),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isFollowed ? IconsaxPlusBold.tick_circle : IconsaxPlusLinear.add,
                                size: 13,
                                color: isFollowed ? Colors.black : BkoTheme.getTextPrimary(context),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isFollowed ? 'Suivi' : 'Suivre',
                                style: BkoTheme.fontPoppins(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isFollowed ? Colors.black : BkoTheme.getTextPrimary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // --- BARRE D'ACTION INFÉRIEURE ---
  Widget _buildBottomBar() {
    final isLastStep = _currentStep == 2;
    final actionLabel = widget.isEditing
        ? 'Enregistrer les modifications'
        : (isLastStep ? 'Découvrir mon accueil' : 'Continuer');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: BkoTheme.getBgObsidian(context),
        border: Border(top: BorderSide(color: BkoTheme.getBgSurface(context))),
      ),
      child: Row(
        children: [
          if (!widget.isEditing && !isLastStep)
            TextButton(
              onPressed: _isSubmitting ? null : _nextStep,
              child: Text(
                'Passer cette étape',
                style: BkoTheme.fontPoppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: BkoTheme.getTextMuted(context),
                ),
              ),
            ),
          const Spacer(),
          SizedBox(
            height: 48,
            child: BkoBounceable(
              onTap: _isSubmitting ? null : (widget.isEditing ? _complete : _nextStep),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _isSubmitting
                      ? BkoTheme.goldAccent.withValues(alpha: 0.5)
                      : BkoTheme.goldAccent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: _isSubmitting
                    ? const EqualizerLoader(size: 16, color: Colors.black)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            actionLabel,
                            style: BkoTheme.fontPoppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                          if (!widget.isEditing && !isLastStep) ...[
                            const SizedBox(width: 8),
                            const Icon(
                              IconsaxPlusLinear.arrow_right_3,
                              size: 15,
                              color: Colors.black,
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
