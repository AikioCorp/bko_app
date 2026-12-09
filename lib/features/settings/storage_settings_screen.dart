import '../../core/widgets/app_header_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../downloads/download_manager.dart';

/// Écran des paramètres de stockage et des téléchargements hors-ligne.
/// Affiche la taille réelle occupée sur l'appareil, le nombre d'épisodes,
/// les réglages Wi-Fi uniquement, la suppression automatique après écoute,
/// et permet d'accéder à la liste des fichiers ou de libérer de l'espace.
class StorageSettingsScreen extends ConsumerStatefulWidget {
  const StorageSettingsScreen({super.key});

  @override
  ConsumerState<StorageSettingsScreen> createState() => _StorageSettingsScreenState();
}

class _StorageSettingsScreenState extends ConsumerState<StorageSettingsScreen> {
  bool _isCleaning = false;

  Future<void> _handleDeleteCompleted() async {
    final notifier = ref.read(downloadProvider.notifier);
    final confirmed = await _showConfirmDialog(
      title: 'Supprimer les épisodes terminés ?',
      message:
          'Seules les copies locales des épisodes que vous avez déjà écoutés seront supprimées. Vos favoris et playlists restent intacts.',
      confirmLabel: 'Supprimer',
      isDestructive: false,
    );

    if (confirmed == true && mounted) {
      setState(() => _isCleaning = true);
      await notifier.deleteCompletedDownloads();
      if (mounted) {
        setState(() => _isCleaning = false);
        BkoHaptics.success();
        BkoToast.showSuccess(
          context,
          title: 'Nettoyage terminé',
          message: 'Épisodes terminés retirés de la mémoire locale.',
        );
      }
    }
  }

  Future<void> _handleClearAll() async {
    final notifier = ref.read(downloadProvider.notifier);
    final confirmed = await _showConfirmDialog(
      title: 'Supprimer tous les fichiers locaux ?',
      message:
          'Toutes les copies hors-ligne sur cet appareil seront effacées pour libérer de l\'espace. Cela ne supprime aucun compte, favori ou historique.',
      confirmLabel: 'Tout effacer',
      isDestructive: true,
    );

    if (confirmed == true && mounted) {
      setState(() => _isCleaning = true);
      await notifier.clearAllDownloads();
      if (mounted) {
        setState(() => _isCleaning = false);
        BkoHaptics.success();
        BkoToast.showSuccess(
          context,
          title: 'Stockage libéré',
          message: 'Toutes les copies locales ont été supprimées.',
        );
      }
    }
  }

  Future<bool?> _showConfirmDialog({
    required String title,
    required String message,
    required String confirmLabel,
    required bool isDestructive,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BkoTheme.getBgSurface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: BkoTheme.getBorderSubtle(context)),
        ),
        title: Text(
          title,
          style: BkoTheme.fontLato(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: BkoTheme.getTextPrimary(context),
          ),
        ),
        content: Text(
          message,
          style: BkoTheme.fontLato(
            fontSize: 13,
            color: BkoTheme.getTextSecondary(context),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Annuler',
              style: BkoTheme.fontLato(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: BkoTheme.getTextSecondary(context),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDestructive
                  ? Theme.of(context).colorScheme.error
                  : BkoTheme.goldAccent,
              foregroundColor: isDestructive ? Colors.white : Colors.black,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(
              confirmLabel,
              style: BkoTheme.fontLato(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(downloadProvider);
    final notifier = ref.read(downloadProvider.notifier);
    final completedTasks =
        tasks.where((t) => t.status == DownloadStatus.completed).toList();
    final settings = ref.watch(smartDownloadSettingsProvider);
    final smartNotifier = ref.read(smartDownloadSettingsProvider.notifier);

    return Scaffold(
      backgroundColor: BkoTheme.getBgObsidian(context),
      appBar: AppBar(
        actions: const [AppHeaderActions()],
        leading: const AppBackButton(),
        title: Text(
          'Téléchargements & stockage',
          style: BkoTheme.fontLato(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: BkoTheme.getTextPrimary(context),
          ),
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        children: [
          // Carte d'espace occupé
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: BkoTheme.getBgSurface(context),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: BkoTheme.getBorderSubtle(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: BkoTheme.goldAccent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: Icon(
                              IconsaxPlusLinear.folder_cloud,
                              color: BkoTheme.getAccent(context),
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Espace utilisé',
                              style: BkoTheme.fontLato(
                                fontSize: 11.5,
                                color: BkoTheme.getTextSecondary(context),
                              ),
                            ),
                            Text(
                              notifier.formattedTotalStorage,
                              style: BkoTheme.fontLato(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: BkoTheme.getTextPrimary(context),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: BkoTheme.getBgSurfaceElevated(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: BkoTheme.getBorderSubtle(context)),
                      ),
                      child: Text(
                        '${completedTasks.length} épisode${completedTasks.length > 1 ? 's' : ''}',
                        style: BkoTheme.fontLato(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: BkoTheme.getAccent(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                BkoBounceable(
                  onTap: () {
                    BkoHaptics.light();
                    context.push('/downloads');
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: BkoTheme.getBgSurfaceElevated(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: BkoTheme.getBorderSubtle(context)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          IconsaxPlusLinear.document_download,
                          size: 18,
                          color: BkoTheme.getTextPrimary(context),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Gérer la liste des fichiers hors-ligne',
                          style: BkoTheme.fontLato(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: BkoTheme.getTextPrimary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section Téléchargement intelligent
          Text(
            'TÉLÉCHARGEMENT INTELLIGENT',
            style: BkoTheme.fontLato(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: BkoTheme.getTextMuted(context),
            ),
          ),
          const SizedBox(height: 10),

          Container(
            decoration: BoxDecoration(
              color: BkoTheme.getBgSurface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: settings.enabled
                    ? BkoTheme.getAccent(context).withValues(alpha: 0.35)
                    : BkoTheme.getBorderSubtle(context),
              ),
            ),
            child: Column(
              children: [
                _buildSwitchTile(
                  context: context,
                  title: 'Activer le téléchargement intelligent',
                  subtitle:
                      'Télécharge automatiquement les derniers épisodes non écoutés de vos émissions suivies.',
                  icon: IconsaxPlusLinear.magicpen,
                  value: settings.enabled,
                  onChanged: (val) async {
                    BkoHaptics.selection();
                    await smartNotifier.updateSettings(enabled: val);
                    if (val) {
                      notifier.runSmartDownloads();
                    }
                  },
                  isFirst: true,
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: BkoTheme.getBorderSubtle(context),
                ),
                _buildSwitchTile(
                  context: context,
                  title: 'Wi-Fi uniquement',
                  subtitle:
                      'Préserve vos données mobiles lors des téléchargements automatiques.',
                  icon: IconsaxPlusLinear.wifi,
                  value: settings.wifiOnly,
                  enabled: settings.enabled,
                  onChanged: (val) {
                    BkoHaptics.selection();
                    smartNotifier.updateSettings(wifiOnly: val);
                  },
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: BkoTheme.getBorderSubtle(context),
                ),
                _buildSwitchTile(
                  context: context,
                  title: 'Supprimer les épisodes déjà écoutés',
                  subtitle:
                      'Efface automatiquement la copie locale dès qu’un épisode est terminé.',
                  icon: IconsaxPlusLinear.trash,
                  value: settings.autoDeletePlayed,
                  enabled: settings.enabled,
                  onChanged: (val) {
                    BkoHaptics.selection();
                    smartNotifier.updateSettings(autoDeletePlayed: val);
                  },
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: BkoTheme.getBorderSubtle(context),
                ),
                _buildEpisodesPerShowTile(
                  context: context,
                  selectedCount: settings.episodesPerShow,
                  enabled: settings.enabled,
                  onSelected: (count) {
                    BkoHaptics.selection();
                    smartNotifier.updateSettings(episodesPerShow: count);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Actions de nettoyage
          Text(
            'LIBÉRATION D\'ESPACE',
            style: BkoTheme.fontLato(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: BkoTheme.getTextMuted(context),
            ),
          ),
          const SizedBox(height: 10),

          Container(
            decoration: BoxDecoration(
              color: BkoTheme.getBgSurface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: BkoTheme.getBorderSubtle(context)),
            ),
            child: Column(
              children: [
                _buildActionTile(
                  context: context,
                  title: 'Supprimer les épisodes terminés',
                  subtitle: 'Conserve les épisodes non terminés et supprime les copies déjà écoutées.',
                  icon: IconsaxPlusLinear.broom,
                  onTap: _isCleaning ? null : _handleDeleteCompleted,
                  isDestructive: false,
                  isFirst: true,
                ),
                Divider(height: 1, thickness: 1, color: BkoTheme.getBorderSubtle(context)),
                _buildActionTile(
                  context: context,
                  title: 'Supprimer toutes les copies locales',
                  subtitle: 'Libère immédiatement l\'ensemble du stockage pris par l\'application.',
                  icon: IconsaxPlusLinear.trash,
                  onTap: _isCleaning ? null : _handleClearAll,
                  isDestructive: true,
                  isLast: true,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Mentions légales & limitations
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: BkoTheme.getBgSurfaceElevated(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: BkoTheme.getBorderSubtle(context)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  IconsaxPlusLinear.shield_tick,
                  size: 20,
                  color: BkoTheme.getTextSecondary(context),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Les flux vidéo tiers (dont YouTube) ne peuvent être téléchargés hors-ligne en raison des conditions générales de diffusion. Seuls les flux natifs audios hébergés sont disponibles au téléchargement.',
                    style: BkoTheme.fontLato(
                      fontSize: 12,
                      color: BkoTheme.getTextSecondary(context),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchTile({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
    bool isFirst = false,
    bool isLast = false,
  }) {
    final accent = BkoTheme.getAccent(context);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.48,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: BkoTheme.getTextPrimary(context)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: BkoTheme.fontLato(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: BkoTheme.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: BkoTheme.fontLato(
                      fontSize: 11.5,
                      color: BkoTheme.getTextSecondary(context),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              value: value,
              onChanged: enabled ? onChanged : null,
              activeThumbColor: accent,
              activeTrackColor: accent.withValues(alpha: 0.3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEpisodesPerShowTile({
    required BuildContext context,
    required int selectedCount,
    required bool enabled,
    required ValueChanged<int> onSelected,
  }) {
    final accent = BkoTheme.getAccent(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final border = BkoTheme.getBorderSubtle(context);
    final textPri = BkoTheme.getTextPrimary(context);
    final textSec = BkoTheme.getTextSecondary(context);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.48,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(IconsaxPlusLinear.music_playlist, size: 22, color: textPri),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Épisodes récents par émission suivie',
                        style: BkoTheme.fontLato(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textPri,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Nombre maximum d’épisodes récents conservés par podcast suivi.',
                        style: BkoTheme.fontLato(
                          fontSize: 11.5,
                          color: textSec,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [1, 2, 3].map((count) {
                final isSelected = selectedCount == count;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: count < 3 ? 8 : 0),
                    child: BkoBounceable(
                      onTap: enabled ? () => onSelected(count) : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? accent.withValues(alpha: 0.16)
                              : surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? accent : border,
                            width: isSelected ? 1.4 : 1.0,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            '$count épisode${count > 1 ? 's' : ''}',
                            style: BkoTheme.fontLato(
                              fontSize: 12.5,
                              fontWeight:
                                  isSelected ? FontWeight.w800 : FontWeight.w600,
                              color: isSelected ? accent : textSec,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback? onTap,
    required bool isDestructive,
    bool isFirst = false,
    bool isLast = false,
  }) {
    final color = isDestructive
        ? Theme.of(context).colorScheme.error
        : BkoTheme.getTextPrimary(context);

    return BkoBounceable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(
            top: isFirst ? const Radius.circular(16) : Radius.zero,
            bottom: isLast ? const Radius.circular(16) : Radius.zero,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: BkoTheme.fontLato(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: BkoTheme.fontLato(
                      fontSize: 11.5,
                      color: BkoTheme.getTextSecondary(context),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              IconsaxPlusLinear.arrow_right_3,
              size: 16,
              color: BkoTheme.getTextMuted(context),
            ),
          ],
        ),
      ),
    );
  }
}
