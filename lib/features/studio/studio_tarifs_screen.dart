import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../../core/network/bko_api.dart';
import '../../core/theme/bko_theme.dart';
import '../../core/widgets/app_back_button.dart';
import '../../core/widgets/app_header_actions.dart';
import '../../core/widgets/bko_bounceable.dart';
import '../../core/widgets/bko_haptics.dart';
import '../../core/widgets/bko_toast.dart';
import '../../core/widgets/phone_number_formatter.dart';
import '../auth/auth_controller.dart';
import 'widgets/studio_ui.dart';

class StudioTarifsScreen extends ConsumerStatefulWidget {
  const StudioTarifsScreen({super.key});

  @override
  ConsumerState<StudioTarifsScreen> createState() => _StudioTarifsScreenState();
}

class _StudioTarifsScreenState extends ConsumerState<StudioTarifsScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _myBookings = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final auth = ref.read(authProvider);

    try {
      final offersRes = await BkoApi.get('/studio-offers', token: auth.token);
      final rawOffers = offersRes is List
          ? offersRes
          : (offersRes is Map && offersRes['data'] is List
              ? offersRes['data'] as List
              : const []);
      final offersList = rawOffers
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      List<Map<String, dynamic>> bookingsList = [];
      if (auth.isAuthenticated && auth.token != null) {
        try {
          final bookingsRes =
              await BkoApi.get('/studio/bookings/my', token: auth.token);
          final rawBookings = bookingsRes is List
              ? bookingsRes
              : (bookingsRes is Map && bookingsRes['data'] is List
                  ? bookingsRes['data'] as List
                  : const []);
          bookingsList = rawBookings
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _offers = offersList;
        _myBookings = bookingsList;
      });
    } catch (_) {
      if (mounted) {
        BkoToast.showError(
          context,
          title: 'Erreur',
          message: 'Impossible de charger les tarifs studio.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openBookingSheet(Map<String, dynamic> offer) {
    final auth = ref.read(authProvider);
    showModalBottomSheet<void>(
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
      builder: (ctx) => _MobileStudioBookingSheet(
        offer: offer,
        authToken: auth.token,
        user: auth.user,
        onBooked: _loadData,
      ),
    );
  }

  String _statusLabel(dynamic status) =>
      const {
        'PENDING': 'En attente',
        'CONFIRMED': 'Confirmée',
        'IN_PROGRESS': 'En cours',
        'COMPLETED': 'Terminée',
        'CANCELLED': 'Annulée',
      }['$status'.toUpperCase()] ??
      '$status';

  String _slotLabel(dynamic slot) =>
      const {
        'MATIN': 'Matin (09h–13h)',
        'APRES_MIDI': 'Après-midi (14h–18h)',
        'JOURNEE': 'Journée complète (09h–18h)',
      }['$slot'.toUpperCase()] ??
      '${slot ?? ''}';

  String _locationLabel(dynamic location) =>
      const {
        'STUDIO_PRINCIPAL': 'Studio Principal',
        'SALLE_CONFERENCE': 'Salle de Conférence',
        'SALLE_VIP': 'Salle VIP',
        'EXTERIEUR': 'Extérieur',
      }['$location'.toUpperCase()] ??
      '${location ?? ''}';

  @override
  Widget build(BuildContext context) {
    final bg = BkoTheme.getBgObsidian(context);
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const AppBackButton(),
        actions: const [AppHeaderActions()],
        title: Text(
          'Tarifs & Studio',
          style: BkoTheme.fontPoppins(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: textPrimary,
          ),
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator.adaptive(
                valueColor: AlwaysStoppedAnimation(BkoTheme.goldAccent),
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadData,
              color: BkoTheme.goldAccent,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                children: [
                  StudioCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: BkoTheme.goldAccent
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Icon(
                                  IconsaxPlusLinear.microphone_2,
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
                                    'Formules & Services Studio',
                                    style: BkoTheme.fontPoppins(
                                      color: textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Micros Shure SM7B, caméras 4K et ingénieur du son dédié.',
                                    style: BkoTheme.fontPoppins(
                                      color: textSecondary,
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_offers.isEmpty)
                    StudioCard(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            IconsaxPlusLinear.calendar,
                            size: 36,
                            color: textSecondary.withValues(alpha: 0.55),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Aucune formule disponible pour le moment',
                            textAlign: TextAlign.center,
                            style: BkoTheme.fontPoppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    const StudioSectionLabel('Nos formules'),
                    const SizedBox(height: 10),
                    ..._offers.map((offer) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: StudioOfferCard(
                          offer: offer,
                          onReserve: () => _openBookingSheet(offer),
                        ),
                      );
                    }),
                  ],
                  if (_myBookings.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    StudioSectionLabel(
                      'Mes réservations studio (${_myBookings.length})',
                    ),
                    const SizedBox(height: 10),
                    ..._myBookings.map((b) {
                      final status = b['status'] ?? 'PENDING';
                      final slotText = _slotLabel(b['timeSlot']);
                      final locText = _locationLabel(b['studioLocation']);
                      final dateText =
                          b['preferredDate']?.toString() ?? 'Date à convenir';
                      final meta = [
                        dateText,
                        if (slotText.isNotEmpty) slotText,
                        if (locText.isNotEmpty) locText,
                      ].join(' • ');

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: StudioCard(
                          padding: const EdgeInsets.all(14),
                          radius: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      b['reference']?.toString() ??
                                          'Réservation Studio',
                                      style: BkoTheme.fontPoppins(
                                        color: accent,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StudioStatusBadge(
                                    label: _statusLabel(status),
                                    tone:
                                        StudioStatusBadge.toneForStatus(status),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                meta,
                                style: BkoTheme.fontPoppins(
                                  color: textPrimary,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (b['estimatedPrice'] != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  b['estimatedPrice'].toString(),
                                  style: BkoTheme.fontPoppins(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
    );
  }
}

class StudioOfferCard extends StatefulWidget {
  final Map<String, dynamic> offer;
  final VoidCallback onReserve;

  const StudioOfferCard({
    super.key,
    required this.offer,
    required this.onReserve,
  });

  @override
  State<StudioOfferCard> createState() => _StudioOfferCardState();
}

class _StudioOfferCardState extends State<StudioOfferCard> {
  bool _isExpanded = false;

  void _toggleDetails() {
    BkoHaptics.light();
    setState(() => _isExpanded = !_isExpanded);
  }

  @override
  Widget build(BuildContext context) {
    final border = BkoTheme.getBorderSubtle(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);
    final accent = BkoTheme.getAccent(context);

    final offer = widget.offer;
    final isPopular = offer['isPopular'] == true;
    final description = offer['description']?.toString().trim() ?? '';
    final features = offer['features'] is List
        ? (offer['features'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];
    final hasDetails = description.isNotEmpty || features.isNotEmpty;

    return StudioCard(
      borderColor: isPopular ? BkoTheme.brandGold : border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isPopular) ...[
                      const StudioStatusBadge(
                        label: 'Populaire',
                        tone: StudioBadgeTone.accent,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      offer['name']?.toString() ?? 'Offre Studio',
                      style: BkoTheme.fontPoppins(
                        color: textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: BkoTheme.brandGold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${offer['price'] ?? ''} ${offer['unit'] ?? 'FCFA'}',
                  style: BkoTheme.fontPoppins(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          if (hasDetails) ...[
            const SizedBox(height: 12),
            Material(
              color: surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _toggleDetails,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isExpanded
                              ? 'Masquer les détails'
                              : 'Voir les détails',
                          style: BkoTheme.fontPoppins(
                            color: textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      AnimatedRotation(
                        turns: _isExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          IconsaxPlusLinear.arrow_down_1,
                          size: 16,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedCrossFade(
              firstChild: const SizedBox.shrink(),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (description.isNotEmpty) ...[
                      Text(
                        description,
                        style: BkoTheme.fontPoppins(
                          color: textSecondary,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      if (features.isNotEmpty) const SizedBox(height: 10),
                    ],
                    ...features.map(
                      (f) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                IconsaxPlusLinear.tick_circle,
                                color: accent,
                                size: 15,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                f,
                                style: BkoTheme.fontPoppins(
                                  color: textPrimary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              crossFadeState: _isExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 220),
              sizeCurve: Curves.easeOutCubic,
            ),
          ],
          const SizedBox(height: 14),
          StudioPrimaryButton(
            label: 'Réserver cette formule',
            icon: IconsaxPlusLinear.calendar_add,
            onTap: widget.onReserve,
          ),
        ],
      ),
    );
  }
}

class _MobileStudioBookingSheet extends StatefulWidget {
  final Map<String, dynamic> offer;
  final String? authToken;
  final Map<String, dynamic>? user;
  final VoidCallback onBooked;

  const _MobileStudioBookingSheet({
    required this.offer,
    required this.authToken,
    required this.user,
    required this.onBooked,
  });

  @override
  State<_MobileStudioBookingSheet> createState() =>
      _MobileStudioBookingSheetState();
}

class _StudioSpaceOption {
  final String key;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool bookable;
  final String? badge;

  const _StudioSpaceOption({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.bookable = true,
    this.badge,
  });
}

class _MobileStudioBookingSheetState extends State<_MobileStudioBookingSheet> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  late DateTime _selectedDate;
  String _timeSlot = 'MATIN';
  String _studioLocation = 'STUDIO_PRINCIPAL';
  List<String> _bookedSlots = [];
  bool _loadingAvailability = false;
  bool _submitting = false;
  String? _formError;

  static const _spaces = <_StudioSpaceOption>[
    _StudioSpaceOption(
      key: 'STUDIO_PRINCIPAL',
      title: 'Studio Principal',
      subtitle: 'Shure SM7B & caméras 4K',
      icon: IconsaxPlusLinear.microphone_2,
    ),
    _StudioSpaceOption(
      key: 'SALLE_CONFERENCE',
      title: 'Salle de Conférence',
      subtitle: 'Tables rondes & débats',
      icon: IconsaxPlusLinear.people,
    ),
    _StudioSpaceOption(
      key: 'SALLE_VIP',
      title: 'Salle VIP',
      subtitle: 'En cours d\'aménagement',
      icon: IconsaxPlusLinear.crown_1,
      bookable: false,
      badge: 'Bientôt',
    ),
    _StudioSpaceOption(
      key: 'EXTERIEUR',
      title: 'Extérieur',
      subtitle: 'Captation hors studio',
      icon: IconsaxPlusLinear.location,
    ),
  ];

  static const _slots = <({String key, String label, String hours, int durationHours})>[
    (key: 'MATIN', label: 'Matin', hours: '09h00 – 13h00', durationHours: 4),
    (key: 'APRES_MIDI', label: 'Après-midi', hours: '14h00 – 18h00', durationHours: 4),
    (key: 'JOURNEE', label: 'Journée', hours: '09h00 – 18h00', durationHours: 9),
  ];

  static DateTime _nextBusinessDay(DateTime from) {
    var candidate = DateTime(from.year, from.month, from.day).add(const Duration(days: 1));
    while (candidate.weekday == DateTime.saturday || candidate.weekday == DateTime.sunday) {
      candidate = candidate.add(const Duration(days: 1));
    }
    return candidate;
  }

  DateTime get _firstBookableDate => _nextBusinessDay(DateTime.now());

  @override
  void initState() {
    super.initState();
    _selectedDate = _firstBookableDate;
    final user = widget.user;
    if (user != null) {
      _nameCtrl.text = user['fullName']?.toString() ?? '';
      _emailCtrl.text = user['email']?.toString() ?? '';
      final rawPhone =
          user['phoneNumber']?.toString() ?? user['phone']?.toString() ?? '';
      if (rawPhone.isNotEmpty) {
        _phoneCtrl.text = PhoneNumberTextInputFormatter.formatMaliNumber(rawPhone);
      }
    }
    _checkAvailability();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  String get _isoDate {
    final y = _selectedDate.year.toString().padLeft(4, '0');
    final m = _selectedDate.month.toString().padLeft(2, '0');
    final d = _selectedDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String get _formattedDate {
    const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.'];
    final dayLabel = days[(_selectedDate.weekday - 1).clamp(0, 6)];
    final d = _selectedDate.day.toString().padLeft(2, '0');
    final m = _selectedDate.month.toString().padLeft(2, '0');
    return '$dayLabel $d/$m/${_selectedDate.year}';
  }

  Future<void> _checkAvailability() async {
    if (mounted) setState(() => _loadingAvailability = true);
    try {
      final res = await BkoApi.get(
        '/studio/bookings/availability?date=$_isoDate&studioLocation=$_studioLocation',
        token: widget.authToken,
      );
      if (!mounted) return;
      final bookedRaw = res is Map
          ? (res['bookedSlots'] ??
              (res['data'] is Map ? res['data']['bookedSlots'] : null))
          : null;
      final list = bookedRaw is List
          ? bookedRaw.map((e) => e.toString().toUpperCase()).toList()
          : <String>[];
      setState(() {
        _bookedSlots = list;
        if (_bookedSlots.contains(_timeSlot)) {
          final firstFree = _slots.where((s) => !_bookedSlots.contains(s.key));
          if (firstFree.isNotEmpty) _timeSlot = firstFree.first.key;
        }
      });
    } catch (_) {
      // Garde les créneaux sélectionnables si la vérification échoue ponctuellement
    } finally {
      if (mounted) setState(() => _loadingAvailability = false);
    }
  }

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final digits = PhoneNumberTextInputFormatter.extractMaliDigits(_phoneCtrl.text);

    if (name.length < 2 || !email.contains('@') || digits.length != 8) {
      BkoHaptics.light();
      setState(() {
        _formError =
            'Renseignez votre nom, une adresse e-mail valide et un numéro Mali à 8 chiffres.';
      });
      BkoToast.showError(
        context,
        title: 'Champs requis',
        message: 'Nom, e-mail et numéro Mali (+223, 8 chiffres) obligatoires.',
      );
      return;
    }

    if (_studioLocation == 'SALLE_VIP') {
      BkoHaptics.light();
      setState(() {
        _formError =
            'La Salle VIP est en cours d\'aménagement. Choisissez un autre espace.';
      });
      return;
    }

    if (_selectedDate.weekday == DateTime.saturday ||
        _selectedDate.weekday == DateTime.sunday) {
      BkoHaptics.light();
      setState(() {
        _formError =
            'Le studio est ouvert du lundi au vendredi (09h00 – 18h00).';
      });
      return;
    }

    if (_bookedSlots.contains(_timeSlot)) {
      setState(() {
        _formError = 'Ce créneau est complet. Choisissez un autre horaire.';
      });
      BkoToast.showError(
        context,
        title: 'Créneau complet',
        message: 'Choisissez un autre créneau disponible.',
      );
      return;
    }

    final slotInfo = _slots.firstWhere(
      (s) => s.key == _timeSlot,
      orElse: () => _slots.first,
    );

    setState(() {
      _submitting = true;
      _formError = null;
    });

    try {
      final offerName = widget.offer['name']?.toString().toLowerCase() ?? '';
      final needType = (offerName.contains('express') || offerName.contains('vid'))
          ? 'VIDEO_PODCAST'
          : 'AUDIO_PODCAST';
      final response = await BkoApi.post(
        '/studio/bookings',
        {
          'needType': needType,
          if (widget.offer['id'] != null) 'offerId': widget.offer['id'].toString(),
          'contactName': name,
          'email': email,
          'phone': digits,
          'countryCode': '+223',
          'preferredDate': _isoDate,
          'timeSlot': _timeSlot,
          'durationHours': slotInfo.durationHours,
          'studioLocation': _studioLocation,
          'estimatedPrice':
              '${widget.offer['price'] ?? ''} ${widget.offer['unit'] ?? 'FCFA'}',
        },
        token: widget.authToken,
      );
      if (!mounted) return;
      final reference = response is Map ? response['reference']?.toString() : null;
      BkoHaptics.success();
      Navigator.of(context).pop();
      widget.onBooked();
      BkoToast.showSuccess(
        context,
        title: 'Réservation enregistrée',
        message: reference != null && reference.isNotEmpty
            ? 'Demande $reference transmise à l\'équipe studio !'
            : 'Votre créneau studio a été transmis à l\'équipe !',
      );
    } catch (e) {
      if (!mounted) return;
      BkoHaptics.error();
      final msg = e is ApiException
          ? e.message
          : 'Impossible d\'enregistrer votre réservation pour le moment.';
      setState(() => _formError = msg);
      BkoToast.showError(
        context,
        title: 'Réservation impossible',
        message: msg,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final textPrimary = BkoTheme.getTextPrimary(context);
    final textSecondary = BkoTheme.getTextSecondary(context);
    final border = BkoTheme.getBorderSubtle(context);
    final surfaceElevated = BkoTheme.getBgSurfaceElevated(context);
    final accent = BkoTheme.getAccent(context);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudioSheetHandle(),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Réserver : ${widget.offer['name'] ?? 'Studio'}',
                          style: BkoTheme.fontPoppins(
                            color: textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.offer['price'] ?? ''} ${widget.offer['unit'] ?? 'FCFA'}',
                          style: BkoTheme.fontPoppins(
                            color: accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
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
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Icon(IconsaxPlusLinear.clock, size: 16, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Lun–Ven • 09h00 à 18h00 • Hors week-ends & min. J+1',
                        style: BkoTheme.fontPoppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_formError != null) ...[
                const SizedBox(height: 12),
                StudioAlertBanner(
                  message: _formError!,
                  tone: StudioBadgeTone.error,
                ),
              ],
              const SizedBox(height: 16),

              const StudioSectionLabel('Date souhaitée'),
              const SizedBox(height: 8),
              BkoBounceable(
                onTap: () async {
                  FocusManager.instance.primaryFocus?.unfocus();
                  final firstDate = _firstBookableDate;
                  final initialDate = _selectedDate.isBefore(firstDate)
                      ? firstDate
                      : _selectedDate;
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: initialDate,
                    firstDate: firstDate,
                    lastDate: DateTime.now().add(const Duration(days: 120)),
                    selectableDayPredicate: (day) =>
                        day.weekday >= DateTime.monday &&
                        day.weekday <= DateTime.friday,
                  );
                  if (picked != null) {
                    BkoHaptics.select();
                    setState(() {
                      _selectedDate = picked;
                      _formError = null;
                    });
                    _checkAvailability();
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    children: [
                      Icon(IconsaxPlusLinear.calendar, color: accent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _formattedDate,
                          style: BkoTheme.fontPoppins(
                            color: textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        'Modifier',
                        style: BkoTheme.fontPoppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        IconsaxPlusLinear.arrow_down_1,
                        size: 16,
                        color: accent,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              const StudioSectionLabel('Espace studio'),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _spaces.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.55,
                ),
                itemBuilder: (ctx, index) {
                  final space = _spaces[index];
                  final selected =
                      space.bookable && _studioLocation == space.key;
                  return BkoBounceable(
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      if (!space.bookable) {
                        BkoHaptics.light();
                        BkoToast.showInfo(
                          context,
                          title: 'Salle VIP bientôt disponible',
                          message:
                              'La Salle VIP est en cours d\'aménagement. Choisissez un autre espace.',
                        );
                        return;
                      }
                      BkoHaptics.select();
                      setState(() {
                        _studioLocation = space.key;
                        _formError = null;
                      });
                      _checkAvailability();
                    },
                    child: Opacity(
                      opacity: space.bookable ? 1.0 : 0.55,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: 0.14)
                              : surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? accent : border,
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Icon(
                                  space.bookable
                                      ? space.icon
                                      : IconsaxPlusLinear.lock_1,
                                  size: 18,
                                  color: selected
                                      ? accent
                                      : (space.bookable
                                          ? textSecondary
                                          : textSecondary.withValues(alpha: 0.7)),
                                ),
                                if (space.badge != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      space.badge!,
                                      style: BkoTheme.fontPoppins(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                  )
                                else if (selected)
                                  Icon(
                                    IconsaxPlusBold.tick_circle,
                                    size: 16,
                                    color: accent,
                                  ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  space.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 12.5,
                                    fontWeight: selected
                                        ? FontWeight.w800
                                        : FontWeight.w700,
                                    color: selected ? accent : textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  space.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: BkoTheme.fontPoppins(
                                    fontSize: 10.5,
                                    color: textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),

              Row(
                children: [
                  const StudioSectionLabel('Créneau horaire'),
                  if (_loadingAvailability) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 1.8,
                        valueColor: AlwaysStoppedAnimation(accent),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _slots.map((slot) {
                  final booked = _bookedSlots.contains(slot.key);
                  final selected = _timeSlot == slot.key && !booked;
                  return BkoBounceable(
                    onTap: booked
                        ? null
                        : () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            BkoHaptics.select();
                            setState(() {
                              _timeSlot = slot.key;
                              _formError = null;
                            });
                          },
                    child: Opacity(
                      opacity: booked ? 0.45 : 1.0,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: 0.14)
                              : surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected ? accent : border,
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              booked ? '${slot.label} (Complet)' : slot.label,
                              style: BkoTheme.fontPoppins(
                                fontSize: 12.5,
                                fontWeight:
                                    selected ? FontWeight.w700 : FontWeight.w600,
                                color: selected ? accent : textPrimary,
                              ),
                            ),
                            Text(
                              slot.hours,
                              style: BkoTheme.fontPoppins(
                                fontSize: 11,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              const StudioSectionLabel('Vos coordonnées'),
              const SizedBox(height: 8),
              TextField(
                controller: _nameCtrl,
                textInputAction: TextInputAction.next,
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'Votre nom *',
                  prefixIcon: Icon(
                    IconsaxPlusLinear.user,
                    size: 18,
                    color: textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'E-mail *',
                  prefixIcon: Icon(
                    IconsaxPlusLinear.sms,
                    size: 18,
                    color: textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                inputFormatters: const [
                  PhoneNumberTextInputFormatter('ML'),
                ],
                style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
                decoration: StudioInputDecoration.build(
                  context,
                  labelText: 'Téléphone (+223, 8 chiffres) *',
                  hintText: '70 00 00 90',
                  prefixIcon: Icon(
                    IconsaxPlusLinear.call,
                    size: 18,
                    color: textSecondary,
                  ),
                ).copyWith(
                  prefixText: '+223 ',
                  prefixStyle: BkoTheme.fontPoppins(
                    color: textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              StudioPrimaryButton(
                label: _submitting ? 'Envoi…' : 'Confirmer la demande',
                icon: IconsaxPlusLinear.tick_circle,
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
