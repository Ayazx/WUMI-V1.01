import 'package:flutter/material.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/phone/pk_phone.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';

/// The immutable value the shared [CompleteMissingInfoForm] captures (M2 — the
/// SAME shape §A1 (Plan 05) and the A4b/A4c claim-completion screens (Plan 09)
/// consume, so the fields + validators cannot drift between the two callers).
class CompleteMissingInfoValue {
  const CompleteMissingInfoValue({
    this.birthDate,
    this.gender,
    this.phone,
  });

  final DateTime? birthDate;
  final String? gender;

  /// The normalized [PkPhone.normalized] digits, or `null` if the phone field
  /// is empty/not yet valid. `null` is valid input — phone is optional in
  /// Plan 05's §A1 (Plan 09's A4b/A4c may require it; that caller enforces its
  /// own required-ness via its own submit-time check).
  final String? phone;
}

/// The shared demographic/contact field group (M2 — single-sourced so §A1 and
/// the Plan-09 claim-completion screens cannot drift): date of birth (via
/// `intl` `d MMM yyyy`), gender, and phone (via [PkPhone], display
/// `03XX-XXXXXXX`, stored normalized). Tokens-only, directional layout,
/// ARB-externalized strings, `flutter_form_builder`-equivalent inline
/// validation (this codebase's established pattern is `TextFormField` +
/// `Form`/`GlobalKey<FormState>`, not the `flutter_form_builder` package —
/// see `register_screen.dart`/`mfa_setup_screen.dart`).
///
/// [showPhone] lets a caller omit the phone row entirely (Plan 05's §A1 does
/// not require phone at identity-capture time; Plan 09's A4b/A4c always show
/// it). DoB + Gender are ALWAYS paired on one row per the locked "compact
/// one-screen" composition (02-UI-SPEC.md Locked Compositions).
class CompleteMissingInfoForm extends StatefulWidget {
  const CompleteMissingInfoForm({
    super.key,
    required this.onChanged,
    this.showPhone = false,
    this.initialBirthDate,
    this.initialGender,
    this.initialPhone,
  });

  /// Invoked whenever any field changes, with the CURRENT value of all three
  /// fields (not just the one that changed) — the parent screen holds this as
  /// its own form state.
  final ValueChanged<CompleteMissingInfoValue> onChanged;

  /// Whether to render the phone field (Plan 09's A4b/A4c pass `true`).
  final bool showPhone;

  final DateTime? initialBirthDate;
  final String? initialGender;
  final String? initialPhone;

  @override
  State<CompleteMissingInfoForm> createState() =>
      _CompleteMissingInfoFormState();
}

class _CompleteMissingInfoFormState extends State<CompleteMissingInfoForm> {
  DateTime? _birthDate;
  String? _gender;
  final _phoneController = TextEditingController();
  String? _phoneError;

  @override
  void initState() {
    super.initState();
    _birthDate = widget.initialBirthDate;
    _gender = widget.initialGender;
    _phoneController.text = widget.initialPhone ?? '';
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  void _emitChange() {
    String? normalizedPhone;
    if (widget.showPhone) {
      final parsed = PkPhone.tryParse(_phoneController.text);
      normalizedPhone = parsed?.normalized;
    }
    widget.onChanged(
      CompleteMissingInfoValue(
        birthDate: _birthDate,
        gender: _gender,
        phone: normalizedPhone,
      ),
    );
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 20),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null) {
      setState(() => _birthDate = picked);
      _emitChange();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final dobDisplay = _birthDate != null
        ? AppDateFormat.of('d MMM yyyy').format(_birthDate!)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // DoB + Gender paired on one row (locked composition, 02-UI-SPEC.md).
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _DateOfBirthField(
                label: l10n.identityDobLabel,
                display: dobDisplay,
                onTap: _pickBirthDate,
              ),
            ),
            SizedBox(width: dimens.md),
            Expanded(
              child: _GenderField(
                label: l10n.identityGenderLabel,
                value: _gender,
                onChanged: (value) {
                  setState(() => _gender = value);
                  _emitChange();
                },
                maleLabel: l10n.identityGenderMale,
                femaleLabel: l10n.identityGenderFemale,
                otherLabel: l10n.identityGenderOther,
              ),
            ),
          ],
        ),
        if (widget.showPhone) ...[
          SizedBox(height: dimens.md),
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: l10n.identityPhoneLabel,
              helperText: l10n.identityPhoneHelper,
              errorText: _phoneError,
            ),
            onChanged: (_) {
              // IN-03 (02-REVIEW.md): clear a previously-shown error the
              // moment the user resumes editing — a stale "invalid phone"
              // must not sit on screen while they are actively correcting
              // the input. Re-validation still happens onEditingComplete
              // only (never mid-typing, which would flag every partial
              // number as invalid).
              if (_phoneError != null) {
                setState(() => _phoneError = null);
              }
              _emitChange();
            },
            onEditingComplete: () {
              final valid = PkPhone.tryParse(_phoneController.text) != null;
              setState(() {
                _phoneError =
                    (!valid && _phoneController.text.isNotEmpty)
                        ? l10n.identityPhoneError
                        : null;
              });
            },
          ),
        ],
      ],
    );
  }
}

class _DateOfBirthField extends StatelessWidget {
  const _DateOfBirthField({
    required this.label,
    required this.display,
    required this.onTap,
  });

  final String label;
  final String? display;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(context.wumiDimens.radiusMd),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Text(
          display ?? '—',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }
}

class _GenderField extends StatelessWidget {
  const _GenderField({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.maleLabel,
    required this.femaleLabel,
    required this.otherLabel,
  });

  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String maleLabel;
  final String femaleLabel;
  final String otherLabel;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      // isExpanded because this dropdown lives in HALF a row (DoB + Gender are
      // paired by the locked composition), and the decorator lays its input
      // slot out TIGHT. Left at the default `false`, DropdownButton builds a
      // `mainAxisSize.min` Row whose selected label takes its natural width —
      // wider than the slot, so it overflows rather than fitting. The slot is
      // narrow: on a 360dp screen the field is ~148dp, and the arrow the
      // decorator injects as a suffixIcon claims a 48dp minimum, leaving the
      // label ~76dp. "Female" fits at scale 1.0 but not at 1.5x. Expanding the
      // item hands it exactly the slot's width instead. No visual change at
      // 1.0 — DropdownButton already aligns centerStart.
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        DropdownMenuItem(value: 'male', child: Text(maleLabel)),
        DropdownMenuItem(value: 'female', child: Text(femaleLabel)),
        DropdownMenuItem(value: 'other', child: Text(otherLabel)),
      ],
      onChanged: onChanged,
    );
  }
}
