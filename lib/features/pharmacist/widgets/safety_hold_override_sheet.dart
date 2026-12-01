import 'package:flutter/material.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../data/pharmacy_safety_hold_repository.dart';

/// Bottom sheet collecting a coded override reason, >=20-character clinical
/// rationale, and step-up password for `api_override_medication_safety_hold`
/// (migration 0212).
class SafetyHoldOverrideSheet extends StatefulWidget {
  const SafetyHoldOverrideSheet({
    super.key,
    required this.onSubmit,
  });

  final Future<void> Function({
    required SafetyHoldOverrideCode codedReason,
    required String rationale,
    required String stepupPassword,
  }) onSubmit;

  @override
  State<SafetyHoldOverrideSheet> createState() =>
      _SafetyHoldOverrideSheetState();
}

class _SafetyHoldOverrideSheetState extends State<SafetyHoldOverrideSheet> {
  final _formKey = GlobalKey<FormState>();
  final _rationaleCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  SafetyHoldOverrideCode _codedReason =
      SafetyHoldOverrideCode.prescriberConfirmed;
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _rationaleCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        codedReason: _codedReason,
        rationale: _rationaleCtrl.text.trim(),
        stepupPassword: _passwordCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is PharmacySafetyHoldException
              ? e.message
              : 'Could not complete safety override.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.lg,
        dimens.lg,
        dimens.lg,
        MediaQuery.viewInsetsOf(context).bottom + dimens.lg,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Override medication safety hold',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.md),
              DropdownButtonFormField<SafetyHoldOverrideCode>(
                initialValue: _codedReason,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Coded clinical reason',
                ),
                items: [
                  for (final c in SafetyHoldOverrideCode.values)
                    DropdownMenuItem(value: c, child: Text(c.label)),
                ],
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _codedReason = v);
                      },
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _rationaleCtrl,
                enabled: !_busy,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Clinical rationale (min 20 characters)',
                ),
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.length < 20) {
                    return 'Enter at least 20 characters explaining clinical justification.';
                  }
                  return null;
                },
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _passwordCtrl,
                enabled: !_busy,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Confirm account password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    tooltip:
                        _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Password is required.' : null,
              ),
              if (_error != null) ...[
                SizedBox(height: dimens.sm),
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: wumi?.labCritical ?? scheme.error,
                      ),
                ),
              ],
              SizedBox(height: dimens.lg),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'Submitting…' : 'Confirm override'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
