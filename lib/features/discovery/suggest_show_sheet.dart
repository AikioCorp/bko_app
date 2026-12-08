import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../studio/widgets/studio_ui.dart';

Future<void> showSuggestShowSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    useSafeArea: true,
    backgroundColor: BkoTheme.getBgSurface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _SuggestShowSheet(),
  );
}

class _SuggestShowSheet extends StatefulWidget {
  const _SuggestShowSheet();

  @override
  State<_SuggestShowSheet> createState() => _SuggestShowSheetState();
}

class _SuggestShowSheetState extends State<_SuggestShowSheet> {
  final _nameCtrl = TextEditingController();
  final _linkCtrl = TextEditingController();
  final _detailsCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _linkCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      BkoHaptics.light();
      setState(() {
        _error = 'Indiquez le nom de l\'émission ou du créateur.';
      });
      BkoToast.showError(
        context,
        title: 'Nom requis',
        message: 'Veuillez indiquer le nom de l\'émission ou du créateur.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await BkoApi.post('/discovery/suggestions', {
        'name': name,
        if (_linkCtrl.text.trim().isNotEmpty) 'sourceUrl': _linkCtrl.text.trim(),
        if (_detailsCtrl.text.trim().isNotEmpty)
          'details': _detailsCtrl.text.trim(),
      });
      if (!mounted) return;
      BkoHaptics.success();
      Navigator.of(context).pop();
      BkoToast.showSuccess(
        context,
        title: 'Suggestion envoyée',
        message: 'Merci ! Votre proposition a été transmise à l\'équipe.',
      );
    } catch (e) {
      if (!mounted) return;
      BkoHaptics.error();
      final msg = e is ApiException
          ? e.message
          : 'Impossible d\'envoyer la suggestion pour le moment.';
      setState(() => _error = msg);
      BkoToast.showError(
        context,
        title: 'Erreur',
        message: msg,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomSafe = MediaQuery.of(context).padding.bottom;
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          20 + bottomInset + (bottomInset == 0 ? bottomSafe : 0),
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudioSheetHandle(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Icon(
                        IconsaxPlusLinear.radio,
                        color: accent,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Proposer une émission',
                          style: BkoTheme.fontPoppins(
                            color: textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Suggérez un podcast, une voix ou une émission à ajouter au catalogue.',
                          style: BkoTheme.fontPoppins(
                            color: textSecondary,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      Navigator.of(context).pop();
                    },
                    icon: Icon(
                      IconsaxPlusLinear.close_circle,
                      color: textSecondary,
                      size: 22,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                StudioAlertBanner(
                  message: _error!,
                  tone: StudioBadgeTone.error,
                ),
              ],
              const SizedBox(height: 18),
              const StudioSectionLabel('Émission ou créateur'),
              const SizedBox(height: 8),
              TextField(
                controller: _nameCtrl,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'Nom de l\'émission ou du créateur *',
                  hintText: 'Ex. Le Débat du Soir',
                  prefixIcon: Icon(
                    IconsaxPlusLinear.microphone_2,
                    size: 18,
                    color: textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkCtrl,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'Lien YouTube, RSS ou site web',
                  hintText: 'https://… (optionnel)',
                  prefixIcon: Icon(
                    IconsaxPlusLinear.link_1,
                    size: 18,
                    color: textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _detailsCtrl,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'Pourquoi recommandez-vous cette voix ?',
                  hintText: 'Thématique, ambiance, fréquence… (optionnel)',
                ).copyWith(alignLabelWithHint: true),
              ),
              const SizedBox(height: 20),
              StudioPrimaryButton(
                label: _submitting ? 'Envoi en cours…' : 'Envoyer ma suggestion',
                icon: IconsaxPlusLinear.send_2,
                loading: _submitting,
                onTap: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
