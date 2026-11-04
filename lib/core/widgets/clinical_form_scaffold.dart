import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// One labelled section of a [ClinicalFormScaffold] — a `titleMedium` header
/// (optionally with a leading icon, e.g. a lock for encrypted fields), then an
/// optional action line (e.g. "Add a vital"), above its [children].
class ClinicalFormSection {
  const ClinicalFormSection({
    required this.title,
    required this.children,
    this.leadingIcon,
    this.trailing,
  });

  /// The section header text (rendered `titleMedium`, 16/600).
  final String title;

  /// An optional icon before the title (e.g. `Symbols.lock` for the encrypted
  /// Note/Assessment section — the 🔒 marker of the approved composition ⑥).
  final IconData? leadingIcon;

  /// An optional section action (e.g. an "Add a vital" text button).
  ///
  /// Rendered on its OWN line beneath the title, aligned to the header end —
  /// never beside the title. An action sharing the header Row is measured at its
  /// full intrinsic width before the title gets any, which starves and then
  /// breaks the title; see `_SectionView.build`.
  final Widget? trailing;

  /// The section body widgets (form fields, chips, steppers, …).
  final List<Widget> children;
}

/// The thin shared clinical-form scaffold (D4-31) — a native Material
/// `Form` + `GlobalKey<FormState>` wrapper (NOT `flutter_form_builder`) that the
/// repeated Phase-4 clinical forms (encounter documentation this plan; order /
/// prescribe / upload in Plans 05/06/07) reuse.
///
/// It owns the [Form] + its key, lays out [sections] as a single scroll, and
/// pins a primary submit button that VALIDATES the form before invoking
/// [onSubmit] — so a required field left empty blocks submit and surfaces its
/// message. Tokens-only (`context.wumiColors.*` / `context.wumiDimens.*`), never
/// a raw hex or magic number; directional layout for RTL.
class ClinicalFormScaffold extends StatefulWidget {
  const ClinicalFormScaffold({
    super.key,
    required this.sections,
    required this.onSubmit,
    required this.submitLabel,
    this.submitting = false,
    this.submitEnabled = true,
    this.submitIcon,
    this.banner,
    this.header,
    this.secondary,
  });

  /// The labelled sections rendered top-to-bottom in a single scroll.
  final List<ClinicalFormSection> sections;

  /// Invoked ONLY when the form validates (all field validators pass).
  final VoidCallback onSubmit;

  /// The primary (sticky) button label, e.g. "Finalize encounter".
  final String submitLabel;

  /// Pulses true while a write is in flight — shows a spinner + disables submit.
  final bool submitting;

  /// When false the primary button is disabled (e.g. a finalized, read-only
  /// encounter); [onSubmit] is never called.
  final bool submitEnabled;

  /// Optional leading icon on the primary button.
  final IconData? submitIcon;

  /// Optional banner pinned ABOVE the scroll (e.g. the draft-restore prompt).
  final Widget? banner;

  /// Optional header rendered at the top of the scroll (e.g. the quiet
  /// "✓ Draft saved" line of composition ⑥).
  final Widget? header;

  /// Optional secondary action rendered under the primary button (e.g. a
  /// destructive "Discard draft" text button).
  final Widget? secondary;

  /// A reusable required-field validator: returns [message] when the value is
  /// null/blank, else null. The single validator the clinical forms share so
  /// required-ness cannot drift between callers.
  static FormFieldValidator<String> requiredValidator(String message) {
    return (value) => (value == null || value.trim().isEmpty) ? message : null;
  }

  @override
  State<ClinicalFormScaffold> createState() => _ClinicalFormScaffoldState();
}

class _ClinicalFormScaffoldState extends State<ClinicalFormScaffold> {
  final _formKey = GlobalKey<FormState>();

  void _handleSubmit() {
    if (!widget.submitEnabled || widget.submitting) return;
    if (_formKey.currentState?.validate() ?? false) {
      widget.onSubmit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;

    return Column(
      children: [
        if (widget.banner != null) widget.banner!,
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: EdgeInsetsDirectional.all(dimens.md),
              children: [
                if (widget.header != null) ...[
                  widget.header!,
                  SizedBox(height: dimens.sm),
                ],
                for (final section in widget.sections)
                  _SectionView(section: section),
                SizedBox(height: dimens.sm),
              ],
            ),
          ),
        ),
        _SubmitBar(
          label: widget.submitLabel,
          icon: widget.submitIcon,
          submitting: widget.submitting,
          enabled: widget.submitEnabled,
          onPressed: _handleSubmit,
          secondary: widget.secondary,
        ),
      ],
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section});

  final ClinicalFormSection section;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // THE HEADER LINE — title only. The title owns the full content width
          // and wraps at spaces.
          Row(
            children: [
              if (section.leadingIcon != null) ...[
                Icon(section.leadingIcon, size: 16, color: colors.primary),
                SizedBox(width: dimens.xs),
              ],
              Expanded(
                child: Text(
                  section.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          // THE ACTION LINE. `trailing` used to be a bare, non-flex sibling of
          // the Expanded title in the Row above — the width-starvation shape: a
          // Row measures its non-flex children at their FULL intrinsic width
          // first and hands the flex child only the remainder, so the caller's
          // button was served before the section title. With the one live
          // trailing ("Add analyte", ~134dp) the title column fell to ~174dp,
          // and as the user's font scale grows the button grows while the column
          // shrinks, until a section title breaks MID-WORD.
          //
          // Giving the trailing a `Flexible` would NOT fix it — that turns it
          // into a flex sibling and the two then SPLIT the row by flex factor,
          // costing the title width even when the button is short. So the action
          // moves to its own line instead: bound the ACTION, never the content
          // (founder rule; the shipped `appointment_action_row` pattern).
          //
          // Fixed HERE, in the scaffold, rather than at the single call site —
          // every clinical form reuses it, and Plans 05/06/07 add order /
          // prescribe / dispense trailings that would otherwise inherit the
          // defect for free.
          if (section.trailing != null) ...[
            SizedBox(height: dimens.xs),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: section.trailing!,
            ),
          ],
          SizedBox(height: dimens.sm),
          ...section.children,
        ],
      ),
    );
  }
}

class _SubmitBar extends StatelessWidget {
  const _SubmitBar({
    required this.label,
    required this.icon,
    required this.submitting,
    required this.enabled,
    required this.onPressed,
    required this.secondary,
  });

  final String label;
  final IconData? icon;
  final bool submitting;
  final bool enabled;
  final VoidCallback onPressed;
  final Widget? secondary;

  Widget _buildButton(BuildContext context) {
    final onPressedOrNull = (enabled && !submitting) ? onPressed : null;
    if (submitting) {
      return FilledButton.icon(
        onPressed: null,
        icon: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Theme.of(context).colorScheme.onPrimary,
          ),
        ),
        label: Text(label),
      );
    }
    if (icon != null) {
      return FilledButton.icon(
        onPressed: onPressedOrNull,
        icon: Icon(icon),
        label: Text(label),
      );
    }
    return FilledButton(onPressed: onPressedOrNull, child: Text(label));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: double.infinity, child: _buildButton(context)),
              if (secondary != null) ...[
                SizedBox(height: dimens.xs),
                secondary!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
