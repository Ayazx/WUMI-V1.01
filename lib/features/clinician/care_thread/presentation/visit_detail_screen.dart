import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../timeline/domain/timeline_entry.dart';
import '../../prescribe/providers/prescribe_provider.dart';
import '../data/care_thread_repository.dart';
import '../domain/care_thread.dart';
import '../providers/care_thread_provider.dart';
import 'widgets/care_thread_section.dart';

/// The clinician CARE-THREAD / VISIT-DETAIL screen (D4-35/36, approved composition
/// ⑪) — Treatment **B · Warm Depth**. Opening a visit reveals its WHOLE thread: the
/// same-topic follow-ups, refills (→ the original), ordered tests + results, and
/// future/past encounters, each its own tappable card (later ↑ / current / earlier
/// ↓). Threads form action-driven — Book-follow-up / Order-a-test / Refill FROM this
/// visit set the care-thread links SILENTLY on the existing write RPCs — plus an
/// optional named episode ("Name this episode").
///
/// All data comes from the AUDITED, consent/vault-scoped `api_get_care_thread`
/// (…0068) — never a direct cross-actor `.select()`. Tokens-only, light + dark AA.
class ClinicianVisitDetailScreen extends ConsumerWidget {
  const ClinicianVisitDetailScreen({super.key, required this.encounterId});

  /// The anchor visit's encounter id — the thread is resolved around it.
  final String encounterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(careThreadProvider(encounterId));

    // The app-bar title carries the current visit's date when the thread has loaded.
    final title = async.maybeWhen(
      data: (t) {
        final at = t.currentItem?.occurredAt;
        return at == null
            ? l10n.careThreadTitle
            : l10n.careThreadVisitTitle(AppDateFormat.of('d MMM yyyy').format(at));
      },
      orElse: () => l10n.careThreadTitle,
    );

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: async.when(
          loading: () => const _ThreadSkeleton(),
          error: (_, __) => _ThreadError(encounterId: encounterId),
          data: (thread) => _ThreadBody(thread: thread),
        ),
      ),
    );
  }
}

class _ThreadBody extends ConsumerWidget {
  const _ThreadBody({required this.thread});

  final CareThread thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final canRefill = ref.watch(canPrescribeProvider).value ?? false;
    final hasFacility = (thread.organizationId ?? '').isNotEmpty;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        // Section header — "Care thread", with the named episode (when present)
        // on its OWN line beneath it.
        //
        // It used to render inline as "Care thread · {episode}", where the static
        // header was the Row's only NON-FLEX child. A Row lays those out at their
        // intrinsic width FIRST and hands the Flexible episode only what is left,
        // so a label that never needs to shrink was squeezing the clinician's own
        // episode name — down to ~14 characters at a 2x text scale, ellipsised.
        // On its own line it gets the full column width and wraps at spaces, so
        // the whole name reads at any text scale (founder rule: nothing
        // meaningful is truncated).
        Text(l10n.careThreadSectionHeader,
            style: Theme.of(context).textTheme.titleMedium),
        if (thread.episode?.title != null &&
            thread.episode!.title!.isNotEmpty) ...[
          SizedBox(height: dimens.xs),
          Text(
            thread.episode!.title!,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
        ],
        SizedBox(height: dimens.md),

        if (thread.isEmpty)
          _EmptyThread()
        else
          CareThreadSection(
            thread: thread,
            onTapItem: (item) => _onTapItem(context, item, thread),
            onRefill: canRefill && hasFacility
                ? (item) => _refill(context, ref, thread, item)
                : null,
          ),

        SizedBox(height: dimens.md),

        // "Name this episode" — the optional named-episode affordance (D4-36).
        _NameEpisodeAction(thread: thread),

        if (hasFacility) ...[
          SizedBox(height: dimens.sm),
          // Book-follow-up / Order-a-test FROM this visit (the action-driven handoff).
          _BookFollowUpAction(thread: thread),
          SizedBox(height: dimens.sm),
          _OrderTestAction(thread: thread),
        ],
      ],
    );
  }

  /// Tapping a card navigates to that item's OWN thread (its own id, D4-36). An
  /// encounter card opens its visit detail; a non-encounter card opens its owning
  /// visit's thread. The current visit / a card with no owning visit is inert.
  void _onTapItem(BuildContext context, CareThreadItem item, CareThread thread) {
    if (item.isCurrent) return;
    final target = item.entryType == TimelineEntryType.encounter
        ? item.resourceId
        : item.encounterId;
    if (target == null || target.isEmpty || target == thread.anchorEncounterId) {
      return;
    }
    context.push(RouteNames.clinicianVisitDetailPath(target));
  }

  /// The Refill handoff (D4-36): fast-path a minimal follow-up encounter threaded to
  /// THIS visit (part_of + episode set silently), then open the prescribe form with
  /// the original prescription as `prior_prescription_id` (the refill→original link).
  Future<void> _refill(BuildContext context, WidgetRef ref, CareThread thread,
      CareThreadItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      final newEncounterId =
          await ref.read(careThreadRepositoryProvider).bookFollowUp(
                patientId: thread.patientId,
                organizationId: thread.organizationId!,
                partOfEncounterId: thread.anchorEncounterId,
                episodeOfCareId: thread.episode?.id,
                errorMessage: l10n.careThreadActionError,
              );
      router.push(RouteNames.clinicianPrescribePath(
        encounterId: newEncounterId,
        patientId: thread.patientId,
        priorPrescriptionId: item.resourceId,
        partOfEncounterId: thread.anchorEncounterId,
        episodeOfCareId: thread.episode?.id,
      ));
    } on CareThreadException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// "Book a follow-up" — opens a fresh encounter form threaded to this visit (its
/// part_of + episode ride the create path and are set silently on finalize).
class _BookFollowUpAction extends StatelessWidget {
  const _BookFollowUpAction({required this.thread});

  final CareThread thread;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => context.push(RouteNames.clinicianEncounterPath(
          patientId: thread.patientId,
          organizationId: thread.organizationId!,
          partOfEncounterId: thread.anchorEncounterId,
          episodeOfCareId: thread.episode?.id,
        )),
        icon: const Icon(Symbols.event_upcoming),
        label: Text(l10n.careThreadBookFollowUp),
      ),
    );
  }
}

/// "Order a test" — fast-paths a minimal follow-up encounter threaded to this visit,
/// then opens the order form (the order joins this thread via that encounter).
class _OrderTestAction extends ConsumerWidget {
  const _OrderTestAction({required this.thread});

  final CareThread thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final router = GoRouter.of(context);
          try {
            final newEncounterId =
                await ref.read(careThreadRepositoryProvider).bookFollowUp(
                      patientId: thread.patientId,
                      organizationId: thread.organizationId!,
                      partOfEncounterId: thread.anchorEncounterId,
                      episodeOfCareId: thread.episode?.id,
                      errorMessage: l10n.careThreadActionError,
                    );
            router.push(RouteNames.clinicianOrderTestPath(
              newEncounterId,
              partOfEncounterId: thread.anchorEncounterId,
            ));
          } on CareThreadException catch (e) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(e.message)));
          }
        },
        icon: const Icon(Symbols.labs),
        label: Text(l10n.careThreadOrderTest),
      ),
    );
  }
}

/// "Name this episode" — opens a dialog to start/name an episode and attach THIS
/// visit to it (D4-36). Shows the episode name once set.
class _NameEpisodeAction extends ConsumerWidget {
  const _NameEpisodeAction({required this.thread});

  final CareThread thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () => _open(context, ref),
        icon: const Icon(Symbols.add, size: 18),
        label: Text(l10n.careThreadNameEpisode),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    // The dialog owns + disposes its controller (see [_NameEpisodeDialog]); disposing a
    // local controller synchronously after `showDialog` races the exit animation and
    // crashes with `_dependents.isEmpty`.
    final title = await showDialog<String>(
      context: context,
      builder: (_) =>
          _NameEpisodeDialog(initialTitle: thread.episode?.title ?? ''),
    );
    if (title == null || title.isEmpty || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(careThreadRepositoryProvider).startEpisode(
            patientId: thread.patientId,
            title: title,
            encounterId: thread.anchorEncounterId,
            errorMessage: l10n.careThreadActionError,
          );
      ref.invalidate(careThreadProvider(thread.anchorEncounterId));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.careThreadEpisodeStarted)));
    } on CareThreadException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// The empty state — "Nothing linked yet…" (04-UI-SPEC §11).
class _EmptyThread extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        children: [
          Icon(Symbols.timeline, color: colors.primary),
          SizedBox(width: dimens.sm),
          Expanded(
            // The theme default (`onSurface`), NOT `textSecondary`: this copy
            // sits on the panel's `accentSoft` fill, measured 4.34 / 4.40 /
            // 4.25 across the three light themes — under the 4.5 floor.
            // `onSurface` on the same fill is 11.58 at worst.
            child: Text(l10n.careThreadEmpty,
                style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

/// Loading — a spine skeleton (UI-SPEC §11 loading state).
class _ThreadSkeleton extends StatelessWidget {
  const _ThreadSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        for (var i = 0; i < 4; i++)
          Card(
            margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: Container(
                height: 40,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Error — the specific load error + Retry (UI-SPEC §11 error state).
class _ThreadError extends ConsumerWidget {
  const _ThreadError({required this.encounterId});

  final String encounterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(l10n.careThreadLoadError,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () =>
                  ref.read(careThreadProvider(encounterId).notifier).refresh(),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.careThreadRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "name this episode" dialog (care-thread). A StatefulWidget so it OWNS + disposes
/// its [TextEditingController] on route unmount — disposing a local controller
/// synchronously after `showDialog` returns races the dialog's exit animation and trips
/// `debugAssertNotDisposed` (the red-screen `_dependents.isEmpty` cascade).
class _NameEpisodeDialog extends StatefulWidget {
  const _NameEpisodeDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_NameEpisodeDialog> createState() => _NameEpisodeDialogState();
}

class _NameEpisodeDialogState extends State<_NameEpisodeDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialTitle);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.careThreadNameEpisode),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: l10n.careThreadNameEpisodeHint),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.careThreadCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.careThreadNameEpisodeSave),
        ),
      ],
    );
  }
}
