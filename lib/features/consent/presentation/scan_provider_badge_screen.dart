import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/widgets/scan_overlay.dart';
import '../../../l10n/app_localizations.dart';
import '../../clinician/badge/domain/provider_badge.dart';
import '../../clinician/badge/providers/provider_badge_provider.dart';
import '../domain/consent_grant.dart';
import '../providers/consent_list_provider.dart';

/// The patient-side scan-provider-badge screen (UI-SPEC §4, DF-45 / D4-06) —
/// Treatment **C · Glass Sky** (camera hero, like the clinician card scan). The
/// patient scans a provider's badge QR → the opaque token resolves to the
/// provider's minimal identity (`api_resolve_provider_badge`) → a confirm
/// ("Share your record with Dr X?") → the STANDARD Phase-2 grant is created via
/// [ConsentListNotifier.grant] (no forked grant path — T-04-37; revoke lives in
/// the existing consent list).
///
/// The hero uses the DEEP chrome (never the bright dark-mode cyan — the locked
/// app-bar rule) and a camera-denied state that never dead-ends.
///
/// Both of those surfaces are the shared [ScanOverlay] / [ScanCameraDenied] kit,
/// which this screen only supplies strings and a CTA to — the private copies
/// that used to live at the bottom of this file were byte-identical to the
/// clinician card scanner's and are gone (see `core/widgets/scan_overlay.dart`
/// for the measured dark-mode contrast defect that promotion also fixed).
class ScanProviderBadgeScreen extends ConsumerStatefulWidget {
  const ScanProviderBadgeScreen({super.key, this.debugToken});

  /// kDebugMode only (FND-06): a SEEDED badge token that simulates a completed
  /// scan — resolved on open so the scan→confirm→grant leg is exercisable WITHOUT
  /// a live camera (the debug jump-menu).
  final String? debugToken;

  @override
  ConsumerState<ScanProviderBadgeScreen> createState() =>
      _ScanProviderBadgeScreenState();
}

class _ScanProviderBadgeScreenState
    extends ConsumerState<ScanProviderBadgeScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handling = false;

  @override
  void initState() {
    super.initState();
    if (kDebugMode && widget.debugToken != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handleToken(widget.debugToken!),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handling) return;
    final code = capture.barcodes
        .map((b) => b.rawValue)
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
    if (code == null) return;
    _handleToken(code);
  }

  /// Resolve the scanned token, then (if it's a real active provider) confirm and
  /// grant via the standard consent flow. On a miss/error the scanner re-arms.
  Future<void> _handleToken(String token) async {
    if (_handling) return;
    _handling = true;
    final l10n = AppLocalizations.of(context)!;

    await ref
        .read(providerBadgeScanProvider.notifier)
        .resolve(token, errorMessage: l10n.scanProviderBadgeError);
    if (!mounted) return;

    final scan = ref.read(providerBadgeScanProvider);
    switch (scan.status) {
      case ScanBadgeStatus.found:
        await _confirmAndGrant(scan.grantee!);
      case ScanBadgeStatus.notFound:
        await _showNotice(
          l10n.scanProviderBadgeNotFoundTitle,
          l10n.scanProviderBadgeNotFoundBody,
        );
        _rearm();
      case ScanBadgeStatus.error:
        _snack(scan.errorMessage ?? l10n.scanProviderBadgeError);
        _rearm();
      case ScanBadgeStatus.idle:
      case ScanBadgeStatus.resolving:
        _rearm();
    }
  }

  Future<void> _confirmAndGrant(ProviderBadgeGrantee grantee) async {
    final l10n = AppLocalizations.of(context)!;
    final providerName = grantee.label ?? l10n.scanProviderBadgeTitle;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.scanProviderBadgeConfirmTitle(providerName)),
        content: Text(l10n.scanProviderBadgeConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.scanProviderBadgeConfirmCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.scanProviderBadgeConfirmShare),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      _rearm();
      return;
    }
    if (!mounted) return;

    // Reuse the Phase-2 grant flow — the scanned badge only supplies the
    // grantee id the standard api_grant_consent consumes (no forked grant path).
    final attempted = await ref
        .read(consentListProvider.notifier)
        .grant(
          granteeType: ConsentGranteeType.provider,
          granteeUserId: grantee.granteeUserId,
          scope: ConsentScope.whole,
          errorMessage: l10n.scanProviderBadgeError,
        );
    if (!mounted) return;

    // The grant could not even be ATTEMPTED (the list never loaded). This used
    // to be indistinguishable from success: `grant` returned void and no state
    // existed to carry an `actionError`, so the null check below passed and the
    // patient was told their record had been shared when nothing was written.
    // Never announce a consent that did not happen.
    if (!attempted) {
      _snack(l10n.scanProviderBadgeError);
      _rearm();
      return;
    }

    final actionError = ref.read(consentListProvider).value?.actionError;
    if (actionError != null) {
      _snack(actionError);
      _rearm();
      return;
    }

    _snack(l10n.scanProviderBadgeGranted(providerName));
    if (!context.mounted) return;
    // GUARDED. `/patient/scan-provider-badge` is a TOP-LEVEL route the debug jump
    // menu enters with `context.go`, so the stack can be ONE page deep — and in
    // go_router 17.3.0 `context.pop()` on an empty back stack THROWS
    // `GoError('There is nothing to pop')`. The grant is written by this point, so
    // the live camera is a dead end: fall back to the consent list, which is where
    // this screen's own "Scan a provider's badge" entry lives and where the new
    // grant now appears.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RouteNames.consentList);
    }
  }

  Future<void> _showNotice(String title, String body) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(AppLocalizations.of(ctx)!.scanProviderBadgeBack),
        ),
      ],
    ),
  );

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Re-arm the scanner for another attempt (a miss/error/cancel is never a dead
  /// end) and reset the resolve state.
  void _rearm() {
    if (!mounted) return;
    ref.read(providerBadgeScanProvider.notifier).reset();
    _handling = false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      // Same deep chrome as the overlay scrim and the denied state — this shows
      // through while the camera warms up and wherever the preview letterboxes.
      backgroundColor: scanChrome(context).bg,
      appBar: AppBar(title: Text(l10n.scanProviderBadgeTitle)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => ScanCameraDenied(
              title: l10n.scanProviderBadgeCameraDeniedTitle,
              body: l10n.scanProviderBadgeCameraDeniedBody,
              actionIcon: Symbols.arrow_back,
              actionLabel: l10n.scanProviderBadgeBack,
              // The directory-search grant path stays available on the consent
              // list, so going back is a real way forward, not a dead end.
              onAction: () => context.pop(),
            ),
            overlayBuilder: (context, constraints) =>
                ScanOverlay(instruction: l10n.scanProviderBadgeInstruction),
          ),
        ],
      ),
    );
  }
}
