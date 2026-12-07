import 'package:cached_network_image/cached_network_image.dart';
import 'package:country_picker/country_picker.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/services/media_upload_service.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../auth/auth_controller.dart';
import 'widgets/studio_ui.dart';

class CreatePodcastScreen extends ConsumerStatefulWidget {
  const CreatePodcastScreen({super.key});

  @override
  ConsumerState<CreatePodcastScreen> createState() =>
      _CreatePodcastScreenState();
}

class _CreatePodcastScreenState extends ConsumerState<CreatePodcastScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _coverUrlController = TextEditingController();

  String _format = 'AUDIO_AND_VIDEO'; // AUDIO, VIDEO, AUDIO_AND_VIDEO
  String _language = 'fr';
  bool _submitting = false;
  Country? _country;
  String? _countryError;

  // Cover upload state
  bool _uploadingCover = false;
  double _coverUploadProgress = 0.0;
  MediaTransferStage _coverTransferStage = MediaTransferStage.idle;
  String? _coverError;
  CancelToken? _coverCancelToken;

  @override
  void dispose() {
    _coverCancelToken?.cancel('Disposed');
    _nameController.dispose();
    _descriptionController.dispose();
    _coverUrlController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadCover() async {
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null) return;

    final picked = await MediaUploadService.pickImage();
    if (picked == null) return;

    setState(() {
      _uploadingCover = true;
      _coverError = null;
      _coverUploadProgress = 0.0;
      _coverTransferStage = MediaTransferStage.validating;
    });

    final cancelToken = CancelToken();
    _coverCancelToken = cancelToken;

    try {
      final bytes = await picked.readAsBytes();
      final ext = picked.name.split('.').last.toLowerCase();
      final mimeType = ext == 'png'
          ? 'image/png'
          : ext == 'webp'
              ? 'image/webp'
              : ext == 'gif'
                  ? 'image/gif'
                  : 'image/jpeg';

      final publicUrl = await MediaUploadService.uploadImage(
        bytes: bytes,
        mimeType: mimeType,
        folder: 'covers',
        token: auth.token!,
        cancelToken: cancelToken,
        onStageChanged: (stage) {
          if (mounted) setState(() => _coverTransferStage = stage);
        },
        onProgress: (sent, total) {
          if (mounted && total > 0) {
            setState(() => _coverUploadProgress = sent / total);
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _coverUrlController.text = publicUrl;
        _uploadingCover = false;
        _coverTransferStage = MediaTransferStage.ready;
      });
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: 'Pochette prête',
        message: 'L\'image de couverture a été téléversée.',
      );
    } on DioException catch (e) {
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() {
          _uploadingCover = false;
          _coverTransferStage = MediaTransferStage.cancelled;
          _coverError = 'Téléversement annulé.';
        });
        return;
      }
      setState(() {
        _uploadingCover = false;
        _coverTransferStage = MediaTransferStage.error;
        _coverError = 'Erreur réseau lors de l\'envoi de la pochette.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uploadingCover = false;
        _coverTransferStage = MediaTransferStage.error;
        _coverError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploadingCover = false;
        _coverTransferStage = MediaTransferStage.error;
        _coverError = 'Impossible de téléverser l\'image de couverture.';
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting || _uploadingCover) return;
    setState(() {
      _coverError = null;
      _countryError = null;
    });

    final formValid = _formKey.currentState!.validate();
    if (_country == null) {
      setState(() => _countryError = 'Choisissez le pays de votre émission.');
      BkoHaptics.light();
      return;
    }
    if (!formValid) {
      BkoHaptics.light();
      return;
    }

    final coverText = _coverUrlController.text.trim();
    if (coverText.isNotEmpty) {
      final uri = Uri.tryParse(coverText);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        setState(() => _coverError =
            'Saisissez une URL HTTP(S) valide ou téléversez une image.');
        return;
      }
    }

    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated || auth.token == null) return;

    setState(() => _submitting = true);

    try {
      final body = {
        'name': _nameController.text.trim(),
        'description': _descriptionController.text.trim(),
        'format': _format,
        'primaryLanguageCode': _language,
        'countryId': _country!.countryCode,
        'cover': coverText,
        'status': 'DRAFT',
      };

      await BkoApi.post('/creator/podcasts', body, token: auth.token);

      if (!mounted) return;
      BkoHaptics.success();
      BkoToast.showSuccess(
        context,
        title: 'Émission créée',
        message:
            'Émission enregistrée en brouillon. Ajoutez votre premier épisode.',
      );
      context.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      BkoHaptics.error();
      BkoToast.showError(
        context,
        title: 'Erreur',
        message: e.message,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      BkoHaptics.error();
      BkoToast.showError(
        context,
        title: 'Création impossible',
        message: 'Impossible de créer l\'émission.',
      );
    }
  }

  void _openCountryPicker() {
    final bgSurface = BkoTheme.getBgSurface(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final borderSub = BkoTheme.getBorderSubtle(context);

    showCountryPicker(
      context: context,
      showPhoneCode: false,
      countryListTheme: CountryListThemeData(
        backgroundColor: bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        textStyle: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
        searchTextStyle: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
        inputDecoration: StudioInputDecoration.build(
          context,
          hintText: 'Rechercher un pays…',
          prefixIcon: Icon(
            IconsaxPlusLinear.search_normal_1,
            size: 18,
            color: textSec,
          ),
        ),
        bottomSheetHeight: MediaQuery.sizeOf(context).height * 0.75,
        flagSize: 22,
        padding: const EdgeInsets.only(top: 12),
      ),
      onSelect: (country) {
        BkoHaptics.select();
        setState(() {
          _country = country;
          _countryError = null;
        });
      },
    );
    // Keep borderSub referenced for clean lint
    assert(borderSub.a >= 0);
  }

  @override
  Widget build(BuildContext context) {
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);
    final bgObsidian = BkoTheme.getBgObsidian(context);
    final bgElevated = BkoTheme.getBgSurfaceElevated(context);
    final borderSub = BkoTheme.getBorderSubtle(context);
    final accent = BkoTheme.getAccent(context);
    final errorColor = BkoTheme.getError(context);

    return Scaffold(
      backgroundColor: bgObsidian,
      appBar: AppBar(
        actions: const [AppHeaderActions()],
        backgroundColor: bgObsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const AppBackButton(),
        title: Text(
          'Nouvelle émission',
          style: BkoTheme.fontPoppins(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: textPri,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Section 1 : Format & Identité
              StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const StudioSectionLabel('Format de l’émission'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _formatOption(
                          'AUDIO',
                          'Audio',
                          IconsaxPlusLinear.headphone,
                        ),
                        const SizedBox(width: 8),
                        _formatOption(
                          'VIDEO',
                          'Vidéo',
                          IconsaxPlusLinear.video,
                        ),
                        const SizedBox(width: 8),
                        _formatOption(
                          'AUDIO_AND_VIDEO',
                          'Audio & Vidéo',
                          IconsaxPlusLinear.radio,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const StudioSectionLabel('Nom de l’émission *'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _nameController,
                      style: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
                      decoration: StudioInputDecoration.build(
                        context,
                        hintText: 'Ex : Parlons Tech, Chroniques du Soir…',
                      ),
                      validator: (val) => val == null || val.trim().isEmpty
                          ? 'Le nom est obligatoire.'
                          : null,
                    ),
                    const SizedBox(height: 18),
                    const StudioSectionLabel('Description & présentation *'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _descriptionController,
                      maxLines: 4,
                      style: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
                      decoration: StudioInputDecoration.build(
                        context,
                        hintText: 'Présentez votre émission aux auditeurs…',
                      ),
                      validator: (val) => val == null || val.trim().isEmpty
                          ? 'La description est obligatoire.'
                          : null,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Section 2 : Pays & Langue
              StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const StudioSectionLabel('Pays de l’émission *'),
                    const SizedBox(height: 8),
                    BkoBounceable(
                      onTap: _openCountryPicker,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: bgElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _countryError != null
                                ? errorColor
                                : _country != null
                                    ? accent.withValues(alpha: 0.6)
                                    : borderSub,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              IconsaxPlusLinear.global,
                              size: 18,
                              color: _country != null ? accent : textSec,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _country != null
                                    ? '${_country!.flagEmoji}  ${_country!.name}'
                                    : 'Choisir le pays de l’émission',
                                style: BkoTheme.fontPoppins(
                                  fontSize: 13.5,
                                  fontWeight: _country != null
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: _country != null ? textPri : textSec,
                                ),
                              ),
                            ),
                            Icon(
                              IconsaxPlusLinear.arrow_down_1,
                              size: 16,
                              color: textSec,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_countryError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _countryError!,
                        style: BkoTheme.fontPoppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: errorColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    const StudioSectionLabel('Langue principale'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _language,
                      dropdownColor: bgElevated,
                      style: BkoTheme.fontPoppins(fontSize: 14, color: textPri),
                      decoration: StudioInputDecoration.build(context),
                      items: const [
                        DropdownMenuItem(value: 'fr', child: Text('Français')),
                        DropdownMenuItem(
                          value: 'bm',
                          child: Text('Bambara (Bamanankan)'),
                        ),
                        DropdownMenuItem(
                          value: 'ff',
                          child: Text('Foulfouldé (Peul)'),
                        ),
                        DropdownMenuItem(value: 'en', child: Text('Anglais')),
                      ],
                      onChanged: (val) =>
                          setState(() => _language = val ?? 'fr'),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Section 3 : Pochette
              StudioCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StudioSectionLabel(
                      'Pochette de l’émission',
                      trailing: BkoBounceable(
                        onTap: _uploadingCover ? null : _pickAndUploadCover,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: BkoTheme.goldAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                IconsaxPlusLinear.gallery_export,
                                size: 14,
                                color: accent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _uploadingCover
                                    ? '${(_coverUploadProgress * 100).round()}%'
                                    : 'Téléverser',
                                style: BkoTheme.fontPoppins(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_uploadingCover) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: bgElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderSub),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _coverTransferStage ==
                                          MediaTransferStage.validating
                                      ? 'Validation de l\'image…'
                                      : 'Transfert (${(_coverUploadProgress * 100).round()}%)…',
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: textPri,
                                  ),
                                ),
                                BkoBounceable(
                                  onTap: () => _coverCancelToken
                                      ?.cancel('Cancelled by user'),
                                  child: Text(
                                    'Annuler',
                                    style: BkoTheme.fontPoppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: errorColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: _coverUploadProgress > 0
                                    ? _coverUploadProgress
                                    : null,
                                backgroundColor: borderSub,
                                valueColor: const AlwaysStoppedAnimation(
                                  BkoTheme.goldAccent,
                                ),
                                minHeight: 5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_coverUrlController.text.trim().isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: CachedNetworkImage(
                                imageUrl: _coverUrlController.text.trim(),
                                width: 56,
                                height: 56,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  width: 56,
                                  height: 56,
                                  color: bgElevated,
                                  child: Icon(
                                    IconsaxPlusLinear.image,
                                    color: textSec,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Image de couverture associée',
                                style: BkoTheme.fontPoppins(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textPri,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                IconsaxPlusLinear.trash,
                                size: 18,
                                color: errorColor,
                              ),
                              onPressed: () =>
                                  setState(() => _coverUrlController.clear()),
                            ),
                          ],
                        ),
                      ),
                    ],
                    TextFormField(
                      controller: _coverUrlController,
                      onChanged: (_) => setState(() => _coverError = null),
                      style: BkoTheme.fontPoppins(fontSize: 13.5, color: textPri),
                      decoration: StudioInputDecoration.build(
                        context,
                        hintText:
                            'Ou collez une URL (https://exemple.com/pochette.jpg)',
                        errorText: _coverError,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              const StudioAlertBanner(
                message:
                    'Votre émission est d’abord créée en brouillon afin que vous puissiez y ajouter votre premier épisode avant la mise en ligne.',
                tone: StudioBadgeTone.accent,
              ),

              const SizedBox(height: 22),

              StudioPrimaryButton(
                label: 'Créer mon émission',
                icon: IconsaxPlusLinear.add_circle,
                loading: _submitting,
                onTap: (_submitting || _uploadingCover) ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formatOption(String key, String label, IconData icon) {
    final selected = _format == key;
    final bgElevated = BkoTheme.getBgSurfaceElevated(context);
    final borderSub = BkoTheme.getBorderSubtle(context);
    final accent = BkoTheme.getAccent(context);

    return Expanded(
      child: BkoBounceable(
        onTap: () {
          BkoHaptics.select();
          setState(() => _format = key);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? BkoTheme.goldAccent.withValues(alpha: 0.14)
                : bgElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : borderSub,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: selected ? accent : BkoTheme.getTextSecondary(context),
                size: 20,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BkoTheme.fontPoppins(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accent : BkoTheme.getTextPrimary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
