import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../auth/auth_controller.dart';
import 'widgets/studio_ui.dart';

class ClaimPodcastScreen extends ConsumerStatefulWidget {
  const ClaimPodcastScreen({super.key});

  @override
  ConsumerState<ClaimPodcastScreen> createState() => _ClaimPodcastScreenState();
}

class _ClaimPodcastScreenState extends ConsumerState<ClaimPodcastScreen> {
  final _form = GlobalKey<FormState>();
  final _slug = TextEditingController();
  final _proof = TextEditingController();
  List<dynamic> _claims = [];
  bool _loadingClaims = true;
  bool _busy = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slug.dispose();
    _proof.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loadingClaims = true);
    try {
      final data =
          await BkoApi.get('/me/claims', token: ref.read(authProvider).token);
      if (mounted) {
        setState(() {
          _claims = data is List ? data : [];
          _loadingClaims = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingClaims = false;
          _error = 'Impossible de charger vos demandes.';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      final rawInput = _slug.text.trim();
      final parsedUri = Uri.tryParse(rawInput);
      final cleanPath = parsedUri != null && parsedUri.pathSegments.isNotEmpty
          ? parsedUri.pathSegments.lastWhere(
              (s) => s.isNotEmpty,
              orElse: () => rawInput,
            )
          : rawInput
              .split('?')
              .first
              .split('#')
              .first
              .split('/')
              .where((part) => part.isNotEmpty)
              .last;
      final slug = cleanPath.trim();
      final token = ref.read(authProvider).token;
      final podcast = await BkoApi.get(
        '/podcasts/${Uri.encodeComponent(slug)}',
        token: token,
      );
      if (podcast is! Map || podcast['id'] == null) {
        throw const FormatException();
      }
      await BkoApi.post(
        '/podcasts/${podcast['id']}/claims',
        {
          'proofDescription': _proof.text.trim(),
          'verificationMethod': 'MANUAL',
        },
        token: token,
      );
      if (!mounted) return;
      BkoHaptics.success();
      setState(() {
        _success =
            'Demande envoyée. Votre propriété sera vérifiée avant tout accès à l’émission.';
      });
      BkoToast.showSuccess(
        context,
        title: 'Demande transmise',
        message: 'Notre équipe va vérifier votre propriété.',
      );
      _slug.clear();
      _proof.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        BkoHaptics.error();
        setState(() {
          _error = error is ApiException
              ? error.message
              : 'Impossible d’envoyer la demande.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bgObsidian = BkoTheme.getBgObsidian(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return Scaffold(
      backgroundColor: bgObsidian,
      appBar: AppBar(
        backgroundColor: bgObsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const AppBackButton(),
        actions: const [AppHeaderActions()],
        title: Text(
          'Revendiquer une émission',
          style: BkoTheme.fontPoppins(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: textPri,
          ),
        ),
      ),
      body: RefreshIndicator(
        color: BkoTheme.goldAccent,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          children: [
            StudioCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Icon(
                        IconsaxPlusLinear.shield_tick,
                        size: 22,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Votre émission existe déjà ?',
                          style: BkoTheme.fontPoppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: textPri,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Demandez à la gérer depuis votre Studio sans créer de doublon. Nous vérifions votre propriété avant de vous accorder l’accès.',
                          style: BkoTheme.fontPoppins(
                            fontSize: 12,
                            color: textSec,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const StudioSectionLabel('Nouvelle demande'),
            const SizedBox(height: 10),
            StudioCard(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lien ou identifiant de l’émission *',
                      style: BkoTheme.fontPoppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textSec,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _slug,
                      style: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
                      decoration: StudioInputDecoration.build(
                        context,
                        hintText: 'https://bamakopodcast.studio/podcasts/mon-show',
                        prefixIcon: Icon(
                          IconsaxPlusLinear.link_21,
                          size: 18,
                          color: textSec,
                        ),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Indiquez votre émission'
                              : null,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Justificatifs de propriété *',
                      style: BkoTheme.fontPoppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textSec,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _proof,
                      maxLines: 4,
                      style: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
                      decoration: StudioInputDecoration.build(
                        context,
                        hintText:
                            'Lien de votre chaîne officielle, adresse e-mail du flux RSS, réseau social vérifié…',
                      ),
                      validator: (value) => (value?.trim().length ?? 0) < 10
                          ? 'Expliquez comment vérifier votre propriété (10 caractères min.)'
                          : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      StudioAlertBanner(
                        message: _error!,
                        tone: StudioBadgeTone.error,
                      ),
                    ],
                    if (_success != null) ...[
                      const SizedBox(height: 14),
                      StudioAlertBanner(
                        message: _success!,
                        tone: StudioBadgeTone.success,
                      ),
                    ],
                    const SizedBox(height: 20),
                    StudioPrimaryButton(
                      label: _busy ? 'Envoi…' : 'Envoyer ma demande',
                      icon: IconsaxPlusLinear.send_2,
                      loading: _busy,
                      onTap: _busy ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            StudioSectionLabel(
              'Mes demandes (${_claims.length})',
              trailing: GestureDetector(
                onTap: _load,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(IconsaxPlusLinear.refresh, size: 14, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      'Actualiser',
                      style: BkoTheme.fontPoppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_loadingClaims)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation(BkoTheme.goldAccent),
                  ),
                ),
              )
            else if (_claims.isEmpty)
              StudioCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      IconsaxPlusLinear.document_text,
                      size: 34,
                      color: textSec.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Aucune demande en cours.',
                      style: BkoTheme.fontPoppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: textPri,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Vos revendications d’émissions apparaîtront ici avec leur statut.',
                      textAlign: TextAlign.center,
                      style: BkoTheme.fontPoppins(fontSize: 12, color: textSec),
                    ),
                  ],
                ),
              )
            else
              ..._claims.map((claim) {
                final map = claim is Map ? claim : const {};
                final status = map['status'];
                final notes = map['reviewNotes']?.toString().trim();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: StudioCard(
                    padding: const EdgeInsets.all(14),
                    radius: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${map['podcast']?['name'] ?? 'Émission'}',
                                style: BkoTheme.fontPoppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: textPri,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StudioStatusBadge(
                              label: _status(status),
                              tone: StudioStatusBadge.toneForStatus(status),
                            ),
                          ],
                        ),
                        if (notes != null && notes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            notes,
                            style: BkoTheme.fontPoppins(
                              fontSize: 12,
                              color: textSec,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  String _status(dynamic status) =>
      const {
        'PENDING': 'En attente',
        'UNDER_REVIEW': 'Vérification',
        'APPROVED': 'Approuvée',
        'REJECTED': 'Refusée',
      }[status] ??
      '$status';
}
