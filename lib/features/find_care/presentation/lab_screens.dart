import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../onboarding/data/w13_rpc.dart';
import '../../onboarding/presentation/w13_widgets.dart';
import '../data/find_care_repository.dart';
import '../data/lab_repository.dart';

String _bookingPath({required String lab, String? order, String? offering}) => Uri(
      path: RouteNames.labBooking,
      queryParameters: {'lab': lab, 'order': ?order, 'offering': ?offering},
    ).toString();

/// Lab tests: tests a doctor ordered, the patient's lab bookings, and lab search.
class LabTestsScreen extends ConsumerStatefulWidget {
  const LabTestsScreen({super.key});

  @override
  ConsumerState<LabTestsScreen> createState() => _LabTestsScreenState();
}

class _LabTestsScreenState extends ConsumerState<LabTestsScreen> {
  final _query = TextEditingController();
  final _city = TextEditingController();
  bool _home = false;
  List<Map<String, dynamic>> _labs = [];
  bool _searched = false;
  bool _directoryOpen = true;
  bool _searching = false;
  Object? _error;

  @override
  void dispose() {
    _query.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final r = await ref.read(labRepositoryProvider).search(query: _query.text, city: _city.text, homeCollection: _home);
      if (!mounted) return;
      setState(() {
        _labs = w13List(r['items']);
        _directoryOpen = r['directory_open'] != false;
        _searched = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final orders = ref.watch(pendingLabOrdersProvider);
    final bookings = ref.watch(myLabBookingsProvider);
    return W13Page(
      title: l.w13LabTitle,
      children: [
        Text(l.w13LabOrdersTitle, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        ...orders.when(
          loading: () => const [LinearProgressIndicator()],
          error: (e, _) => [InlineBanner(message: w13ErrorText(l, e), isError: true)],
          data: (o) => [
            if (w13List(o['items']).isEmpty) Text(l.w13LabNoOrders, style: theme.textTheme.bodyMedium),
            for (final item in w13List(o['items']))
              W13ChoiceTile(
                key: Key('lab_order_${item['service_request_id']}'),
                title: '${item['test_display'] ?? ''}',
                subtitle: [
                  if (item['ordered_by'] is String) l.w13LabOrderedBy(item['ordered_by'] as String),
                  if (w13Map(item['target_lab'])?['name'] is String) w13Map(item['target_lab'])!['name'] as String,
                ].join(' · '),
                icon: Icons.science_outlined,
                onTap: () {
                  final slug = w13Map(item['target_lab'])?['slug'] as String?;
                  if (slug != null) {
                    context.push(_bookingPath(lab: slug, order: '${item['service_request_id']}'));
                  } else {
                    _query.text = '${item['test_display'] ?? ''}';
                    _search();
                  }
                },
              ),
          ],
        ),
        SizedBox(height: dimens.lg),
        Text(l.w13LabBookingsTitle, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        ...bookings.when(
          loading: () => const [LinearProgressIndicator()],
          error: (e, _) => [InlineBanner(message: w13ErrorText(l, e), isError: true)],
          data: (b) => [
            if (b['booking_open'] == false) InlineBanner(message: l.w13LabBookingOff, isError: false),
            if (w13List(b['items']).isEmpty) Text(l.w13LabNoBookings, style: theme.textTheme.bodyMedium),
            for (final item in w13List(b['items'])) _BookingCard(booking: item),
          ],
        ),
        SizedBox(height: dimens.lg),
        Text(l.w13LabSearchTitle, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        TextField(
          key: const Key('lab_query'),
          controller: _query,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(labelText: l.w13LabSearchHint, prefixIcon: const Icon(Icons.search)),
          onSubmitted: (_) => _search(),
        ),
        SizedBox(height: dimens.sm),
        TextField(
          controller: _city,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(labelText: l.w13FcCity, prefixIcon: const Icon(Icons.place_outlined)),
          onSubmitted: (_) => _search(),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.w13LabHomeOnly),
          value: _home,
          onChanged: (v) => setState(() => _home = v),
        ),
        W13PrimaryButton(key: const Key('lab_search'), label: l.w13LabSearch, busy: _searching, onPressed: _search),
        W13ErrorLine(error: _error),
        SizedBox(height: dimens.md),
        if (_searched && !_directoryOpen)
          EmptyState(icon: Icons.schedule, title: l.w13FcComingSoonTitle, body: l.w13LabComingSoonBody)
        else if (_searched && _labs.isEmpty)
          EmptyState(icon: Icons.search_off, title: l.w13FcNoResultsTitle, body: l.w13FcNoResultsBody),
        for (final lab in _labs)
          W13ChoiceTile(
            key: Key('lab_${lab['slug']}'),
            title: '${lab['name'] ?? ''}',
            subtitle: [
              [lab['area'], lab['city']].whereType<String>().join(', '),
              if (lab['home_collection'] == true) l.w13LabHomeAvailable,
            ].where((s) => s.isNotEmpty).join(' · '),
            icon: Icons.biotech_outlined,
            onTap: () => context.push(RouteNames.patientLabProfilePath('${lab['slug']}')),
          ),
      ],
    );
  }
}

String labBookingStatusText(AppLocalizations l, Object? status) => switch (status) {
      'requested' => l.w13LabStRequested,
      'confirmed' => l.w13LabStConfirmed,
      'collected' => l.w13LabStCollected,
      'cancelled' => l.w13LabStCancelled,
      'no_show' => l.w13LabStNoShow,
      _ => '$status',
    };

class _BookingCard extends ConsumerStatefulWidget {
  const _BookingCard({required this.booking});

  final Map<String, dynamic> booking;

  @override
  ConsumerState<_BookingCard> createState() => _BookingCardState();
}

class _BookingCardState extends ConsumerState<_BookingCard> {
  bool _busy = false;
  Object? _error;

  Future<void> _cancel() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(labRepositoryProvider).cancel('${widget.booking['booking_id']}');
      ref.invalidate(myLabBookingsProvider);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final b = widget.booking;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final lab = w13Map(b['lab']) ?? const {};
    final start = DateTime.tryParse('${b['slot_start'] ?? ''}')?.toLocal();
    final open = b['status'] == 'requested' || b['status'] == 'confirmed';
    return Card(
      key: Key('lab_booking_${b['booking_id']}'),
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${lab['name'] ?? ''}', style: theme.textTheme.titleSmall),
            Text([for (final t in w13List(b['tests'])) '${t['name'] ?? ''}'].join(', ')),
            Text(
              [
                labBookingStatusText(l, b['status']),
                if (start != null) MaterialLocalizations.of(context).formatMediumDate(start),
                if (start != null) TimeOfDay.fromDateTime(start).format(context),
                b['mode'] == 'home_collection' ? l.w13LabModeHome : l.w13LabModeVisit,
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            if (b['needs_prompt_care'] == true) ...[
              SizedBox(height: dimens.xs),
              InlineBanner(message: l.w13LabPromptCare, isError: true),
            ],
            if (open)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(onPressed: _busy ? null : _cancel, child: Text(l.w13LabCancel)),
              ),
            W13ErrorLine(error: _error),
          ],
        ),
      ),
    );
  }
}

/// A lab's page: address, home collection areas and the test menu.
class LabProfileScreen extends ConsumerWidget {
  const LabProfileScreen({super.key, required this.slug, this.serviceRequestId});

  final String slug;

  /// A doctor's order being placed at this lab, when arriving from "Tests your doctor ordered".
  final String? serviceRequestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final async = ref.watch(labProfileProvider(slug));
    return W13Page(
      title: l.w13LabProfileTitle,
      children: async.when(
        loading: () => const [Center(child: CircularProgressIndicator())],
        error: (e, _) => [InlineBanner(message: w13ErrorText(l, e), isError: true)],
        data: (lab) {
          final address = w13Map(lab['address']) ?? const {};
          return [
            Text('${lab['name'] ?? ''}', style: theme.textTheme.headlineSmall),
            Text([address['area'], address['city']].whereType<String>().join(', ')),
            for (final a in w13List(lab['home_collection_areas']))
              Text(
                l.w13LabHomeArea('${a['city'] ?? ''}', formatFee({'amount_minor': a['fee_minor'], 'currency': a['currency'] ?? 'PKR'}) ?? '-'),
                style: theme.textTheme.bodySmall,
              ),
            SizedBox(height: dimens.lg),
            Text(l.w13LabTestsTitle, style: theme.textTheme.titleMedium),
            for (final o in w13List(lab['offerings']))
              ListTile(
                key: Key('lab_offering_${o['offering_id']}'),
                contentPadding: EdgeInsets.zero,
                title: Text('${o['name'] ?? ''}'),
                subtitle: Text([
                  ?formatFee({'amount_minor': o['price_minor'], 'currency': o['currency'] ?? 'PKR'}),
                  if (o['preparation'] is String) o['preparation'] as String,
                  if (o['requires_order'] != 'never') l.w13LabNeedsOrder,
                ].join(' · ')),
                trailing: (serviceRequestId != null || (o['requires_order'] == 'never' && o['self_order_available'] == true))
                    ? TextButton(
                        onPressed: () => context.push(
                          _bookingPath(lab: slug, order: serviceRequestId, offering: serviceRequestId == null ? '${o['offering_id']}' : null),
                        ),
                        child: Text(l.w13LabBook),
                      )
                    : null,
              ),
          ];
        },
      ),
    );
  }
}

/// Request a lab visit or home collection at a proposed time (the lab confirms).
class LabBookingScreen extends ConsumerStatefulWidget {
  const LabBookingScreen({super.key, this.labSlug, this.serviceRequestId, this.offeringId});

  final String? labSlug;
  final String? serviceRequestId;
  final String? offeringId;

  @override
  ConsumerState<LabBookingScreen> createState() => _LabBookingScreenState();
}

class _LabBookingScreenState extends ConsumerState<LabBookingScreen> {
  String _mode = 'walk_in';
  DateTime? _day;
  TimeOfDay? _time;
  final _line1 = TextEditingController();
  final _area = TextEditingController();
  final _city = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  Object? _error;
  String? _requestId;
  bool _done = false;

  @override
  void dispose() {
    for (final c in [_line1, _area, _city, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime? get _slot =>
      _day == null || _time == null ? null : DateTime(_day!.year, _day!.month, _day!.day, _time!.hour, _time!.minute);

  Future<void> _book(Map<String, dynamic> lab, String patientId) async {
    final slot = _slot;
    if (slot == null) {
      setState(() => _error = const W13Failure('invalid_argument'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _requestId ??= newRequestId();
    try {
      await ref.read(labRepositoryProvider).book(
            patientId: patientId,
            facilityId: '${lab['facility_id']}',
            offeringIds: [?widget.offeringId],
            serviceRequestId: widget.serviceRequestId,
            mode: _mode,
            slotStart: slot,
            address: _mode == 'home_collection'
                ? {
                    'line1': _line1.text.trim(),
                    'area': _area.text.trim(),
                    'city': _city.text.trim(),
                    'contact_phone': _phone.text.trim(),
                  }
                : null,
            requestId: _requestId!,
          );
      ref.invalidate(myLabBookingsProvider);
      ref.invalidate(pendingLabOrdersProvider);
      if (mounted) setState(() => _done = true);
    } on W13Failure catch (e) {
      if (!e.offline) _requestId = null;
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final slug = widget.labSlug;
    if (slug == null || slug.isEmpty) {
      return W13Page(title: l.w13LabBookTitle, children: [InlineBanner(message: l.w13ErrListingNotFound, isError: true)]);
    }
    if (_done) {
      return W13Page(
        title: l.w13LabBookTitle,
        children: [
          Text(l.w13LabRequestedTitle, style: theme.textTheme.headlineSmall),
          SizedBox(height: dimens.sm),
          Text(l.w13LabRequestedBody),
          SizedBox(height: dimens.lg),
          W13PrimaryButton(label: l.w13HhDone, onPressed: () => context.go(RouteNames.labSearch)),
        ],
      );
    }
    final labAsync = ref.watch(labProfileProvider(slug));
    final mine = ref.watch(myLabBookingsProvider);
    final lab = labAsync.value;
    final me = mine.value;
    if (lab == null || me == null) {
      final err = labAsync.error ?? mine.error;
      return W13Page(
        title: l.w13LabBookTitle,
        children: [
          if (err != null)
            InlineBanner(message: w13ErrorText(l, err), isError: true)
          else
            const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (me['booking_open'] == false) {
      return W13Page(title: l.w13LabBookTitle, children: [InlineBanner(message: l.w13LabBookingOff, isError: false)]);
    }
    final offering = w13List(lab['offerings']).where((o) => o['offering_id'] == widget.offeringId).firstOrNull;
    final homeOk = w13List(lab['home_collection_areas']).isNotEmpty && (offering == null || offering['home_collection'] == true);
    final now = DateTime.now();
    final slot = _slot;
    return W13Page(
      title: l.w13LabBookTitle,
      children: [
        Text('${lab['name'] ?? ''}', style: theme.textTheme.titleMedium),
        if (offering != null) Text('${offering['name'] ?? ''}'),
        if (offering?['preparation'] is String) ...[
          SizedBox(height: dimens.sm),
          InlineBanner(message: l.w13LabPreparation(offering!['preparation'] as String), isError: false),
        ],
        SizedBox(height: dimens.lg),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'walk_in', label: Text(l.w13LabModeVisit)),
            ButtonSegment(value: 'home_collection', label: Text(l.w13LabModeHome), enabled: homeOk),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        SizedBox(height: dimens.lg),
        Text(l.w13LabWhen, style: theme.textTheme.titleSmall),
        Text(l.w13LabWhenHelp, style: theme.textTheme.bodySmall),
        SizedBox(height: dimens.sm),
        Wrap(
          spacing: dimens.sm,
          children: [
            OutlinedButton.icon(
              key: const Key('lab_pickDay'),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(_day == null ? l.w13HhPickDate : MaterialLocalizations.of(context).formatMediumDate(_day!)),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 29)),
                  initialDate: _day ?? now,
                );
                if (d != null) setState(() => _day = d);
              },
            ),
            OutlinedButton.icon(
              key: const Key('lab_pickTime'),
              icon: const Icon(Icons.schedule),
              label: Text(_time == null ? l.w13LabPickTime : _time!.format(context)),
              onPressed: () async {
                final t = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0));
                if (t != null) setState(() => _time = t);
              },
            ),
          ],
        ),
        if (slot != null && slot.isBefore(now)) Text(l.w13LabPastTime, style: TextStyle(color: theme.colorScheme.error)),
        if (_mode == 'home_collection') ...[
          SizedBox(height: dimens.lg),
          TextField(controller: _line1, decoration: InputDecoration(labelText: l.w13LabAddressLine)),
          TextField(controller: _area, decoration: InputDecoration(labelText: l.w13LabArea)),
          TextField(controller: _city, decoration: InputDecoration(labelText: l.w13LabCity)),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ -]'))],
            decoration: InputDecoration(labelText: l.w13LabPhone),
          ),
        ],
        SizedBox(height: dimens.lg),
        W13PrimaryButton(
          key: const Key('lab_book'),
          label: l.w13LabSendRequest,
          busy: _busy,
          onPressed: slot == null || slot.isBefore(now) ? null : () => _book(lab, '${me['patient_id']}'),
        ),
        W13ErrorLine(error: _error),
      ],
    );
  }
}
