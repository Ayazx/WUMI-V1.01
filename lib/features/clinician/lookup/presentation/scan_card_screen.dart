import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/widgets/scan_overlay.dart';
import '../../../../l10n/app_localizations.dart';
import '../providers/clinician_lookup_provider.dart';
import 'patient_lookup_screen.dart' show showTreatmentOpenSheet;

/// QR scan surface (UI-SPEC §2 · C Glass Sky). A live [MobileScanner] camera hero
/// with a frosted scan-frame overlay + a one-line instruction; on a valid QR read
/// it pops the opaque `card_token` back to the lookup screen (which runs the
/// identity-only lookup, then the audited open). The hero uses the DEEP chrome
/// (never the bright dark-mode cyan — the locked app-bar rule) and a
/// camera-denied state that offers **Enter CNIC** (never a crash).
///
/// Both of those surfaces are the shared [ScanOverlay] / [ScanCameraDenied] kit,
/// which this screen only supplies strings and a CTA to — the private copies
/// that used to live at the bottom of this file were byte-identical to the
/// provider-badge scanner's and are gone (see `core/widgets/scan_overlay.dart`
/// for the measured dark-mode contrast defect that promotion also fixed).
class ScanCardScreen extends ConsumerStatefulWidget {
  const ScanCardScreen({super.key, this.debugToken});

  /// kDebugMode only (FND-06): a SEEDED card_token that simulates a completed
  /// scan — resolved on open so the scan→result→open leg is exercisable WITHOUT a
  /// live camera (the debug jump-menu + the Plan-12 Patrol E2E).
  final String? debugToken;

  @override
  ConsumerState<ScanCardScreen> createState() => _ScanCardScreenState();
}

class _ScanCardScreenState extends ConsumerState<ScanCardScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    if (kDebugMode && widget.debugToken != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveDebugToken());
    }
  }

  Future<void> _resolveDebugToken() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    await ref
        .read(clinicianLookupProvider.notifier)
        .lookupByCardToken(
          widget.debugToken!,
          errorMessage: l10n.clinicianLookupError,
        );
    if (!mounted) return;
    final st = ref.read(clinicianLookupProvider);
    if (st.status == LookupStatus.found && st.result != null) {
      await showTreatmentOpenSheet(context, ref, st.result!);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final code = capture.barcodes
        .map((b) => b.rawValue)
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
    if (code == null) return;
    _handled = true;
    context.pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      // Same deep chrome as the overlay scrim and the denied state — this shows
      // through while the camera warms up and wherever the preview letterboxes.
      backgroundColor: scanChrome(context).bg,
      appBar: AppBar(title: Text(l10n.clinicianScanTitle)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => ScanCameraDenied(
              title: l10n.clinicianScanCameraDeniedTitle,
              body: l10n.clinicianScanCameraDeniedBody,
              actionIcon: Symbols.badge,
              actionLabel: l10n.clinicianScanEnterCnic,
              // Pops null, so the lookup screen keeps its CNIC field focused.
              onAction: () => context.pop(),
            ),
            overlayBuilder: (context, constraints) =>
                ScanOverlay(instruction: l10n.clinicianScanInstruction),
          ),
        ],
      ),
    );
  }
}
