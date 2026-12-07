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
        'MATIN': 'Matin (09h–12h)',
        'APRES_MIDI': 'Après-midi (14h–17h)',
        'SOIREE': 'Soirée (18h–21h)',
        'JOURNEE': 'Journée complète',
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
    final border = BkoTheme.getBorderSubtle(context);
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
                      final isPopular = offer['isPopular'] == true;
                      final features = offer['features'] is List
                          ? (offer['features'] as List)
                              .map((e) => e.toString())
                              .toList()
                          : <String>[];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: StudioCard(
                          borderColor: isPopular ? accent : border,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (isPopular) ...[
                                          const StudioStatusBadge(
                                            label: 'Populaire',
                                            tone: StudioBadgeTone.accent,
                                          ),
                                          const SizedBox(height: 6),
                                        ],
                                        Text(
                                          offer['name']?.toString() ??
                                              'Offre Studio',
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
                                      color: BkoTheme.goldAccent
                                          .withValues(alpha: 0.14),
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
                              if (offer['description'] != null &&
                                  offer['description']
                                      .toString()
                                      .trim()
                                      .isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  offer['description'].toString(),
                                  style: BkoTheme.fontPoppins(
                                    color: textSecondary,
                                    fontSize: 12.5,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                              if (features.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                ...features.take(4).map(
                                      (f) => Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                  top: 2),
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
                              const SizedBox(height: 14),
                              StudioPrimaryButton(
                                label: 'Réserver cette formule',
                                icon: IconsaxPlusLinear.calendar_add,
                                onTap: () => _openBookingSheet(offer),
                              ),
                            ],
                          ),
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

class _MobileStudioBookingSheetState extends State<_MobileStudioBookingSheet> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now().add(const Duration(days: 1));
  String _timeSlot = 'MATIN';
  String _studioLocation = 'STUDIO_PRINCIPAL';
  List<String> _bookedSlots = [];
  bool _submitting = false;

  static const _slots = <({String key, String label, String hours})>[
    (key: 'MATIN', label: 'Matin', hours: '09h – 12h'),
    (key: 'APRES_MIDI', label: 'Après-midi', hours: '14h – 17h'),
    (key: 'SOIREE', label: 'Soirée', hours: '18h – 21h'),
    (key: 'JOURNEE', label: 'Journée', hours: '09h – 18h'),
  ];

  @override
  void initState() {
    super.initState();
    final user = widget.user;
    if (user != null) {
      _nameCtrl.text = user['fullName']?.toString() ?? '';
      _emailCtrl.text = user['email']?.toString() ?? '';
      final rawPhone = user['phone']?.toString() ?? '';
      if (rawPhone.isNotEmpty) {
        final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
        _phoneCtrl.text =
            digits.length >= 8 ? digits.substring(digits.length - 8) : digits;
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
    final d = _selectedDate.day.toString().padLeft(2, '0');
    final m = _selectedDate.month.toString().padLeft(2, '0');
    return '$d/$m/${_selectedDate.year}';
  }

  Future<void> _checkAvailability() async {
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
          ? bookedRaw.map((e) => e.toString()).toList()
          : <String>[];
      setState(() {
        _bookedSlots = list;
        if (_bookedSlots.contains(_timeSlot)) {
          final firstFree = _slots.where((s) => !_bookedSlots.contains(s.key));
          if (firstFree.isNotEmpty) _timeSlot = firstFree.first.key;
        }
      });
    } catch (_) {}
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (name.length < 2 || !email.contains('@') || digits.length < 8) {
      BkoHaptics.light();
      BkoToast.showError(
        context,
        title: 'Champs requis',
        message: 'Renseignez votre nom, e-mail et numéro à 8 chiffres.',
      );
      return;
    }

    if (_bookedSlots.contains(_timeSlot)) {
      BkoToast.showError(
        context,
        title: 'Créneau complet',
        message: 'Choisissez un autre créneau disponible.',
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final needType =
          (widget.offer['name']?.toString().toLowerCase().contains('express') ??
                  false)
              ? 'VIDEO_PODCAST'
              : 'AUDIO_PODCAST';
      await BkoApi.post(
        '/studio/bookings',
        {
          'needType': needType,
          'offerId': widget.offer['id'],
          'contactName': name,
          'email': email,
          'phone': digits.substring(0, digits.length > 8 ? 8 : digits.length),
          'countryCode': '+223',
          'preferredDate': _isoDate,
          'timeSlot': _timeSlot,
          'durationHours': 2,
          'studioLocation': _studioLocation,
          'estimatedPrice':
              '${widget.offer['price'] ?? ''} ${widget.offer['unit'] ?? 'FCFA'}',
        },
        token: widget.authToken,
      );
      if (!mounted) return;
      BkoHaptics.success();
      Navigator.of(context).pop();
      widget.onBooked();
      BkoToast.showSuccess(
        context,
        title: 'Demande enregistrée',
        message: 'Votre créneau studio a été transmis à l\'équipe !',
      );
    } catch (e) {
      if (!mounted) return;
      BkoHaptics.error();
      final msg = e is ApiException ? e.message : e.toString();
      BkoToast.showError(
        context,
        title: 'Créneau indisponible',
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

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SingleChildScrollView(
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
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    IconsaxPlusLinear.close_circle,
                    color: textSecondary,
                    size: 22,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            const StudioSectionLabel('Date & espace'),
            const SizedBox(height: 8),
            BkoBounceable(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 120)),
                );
                if (picked != null) {
                  BkoHaptics.select();
                  setState(() => _selectedDate = picked);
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
                        'Date souhaitée : $_formattedDate',
                        style: BkoTheme.fontPoppins(
                          color: textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      IconsaxPlusLinear.arrow_down_1,
                      size: 16,
                      color: textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _studioLocation,
              dropdownColor: surfaceElevated,
              style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 13.5),
              decoration: StudioInputDecoration.build(
                context,
                labelText: 'Espace studio',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'STUDIO_PRINCIPAL',
                  child: Text('Studio Principal / Annexe'),
                ),
                DropdownMenuItem(
                  value: 'SALLE_CONFERENCE',
                  child: Text('Salle de Conférence'),
                ),
                DropdownMenuItem(
                  value: 'SALLE_VIP',
                  child: Text('Salle VIP'),
                ),
                DropdownMenuItem(
                  value: 'EXTERIEUR',
                  child: Text('Extérieur (Bamako)'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => _studioLocation = v);
                  _checkAvailability();
                }
              },
            ),
            const SizedBox(height: 16),

            const StudioSectionLabel('Créneau horaire'),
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
                          BkoHaptics.select();
                          setState(() => _timeSlot = slot.key);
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
                            ? BkoTheme.goldAccent.withValues(alpha: 0.14)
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
              maxLength: 11,
              style: BkoTheme.fontPoppins(color: textPrimary, fontSize: 14),
              decoration: StudioInputDecoration.build(
                context,
                labelText: 'Téléphone (+223, 8 chiffres) *',
                hintText: '66 00 00 00',
                hideCounter: true,
                prefixIcon: Icon(
                  IconsaxPlusLinear.call,
                  size: 18,
                  color: textSecondary,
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
    );
  }
}
