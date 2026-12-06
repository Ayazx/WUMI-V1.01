import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../domain/clinical_completion.dart';
import '../../domain/consultation_document.dart';

typedef _FieldSpec = ({
  String key,
  String label,
  List<String> options,
  List<String> vocabulary,
});

_FieldSpec _field(
  String key,
  String label, {
  List<String> options = const [],
  List<String> vocabulary = const [],
}) => (key: key, label: label, options: options, vocabulary: vocabulary);

const _reviewOptions = [
  'Reviewed and verified',
  'Patient-reported, not yet verified',
  'Unknown',
  'Unavailable',
  'Declined',
  'Deferred',
  'Not indicated',
];

final _history = [
  _field('historySource', 'History sources and verification'),
  _field(
    'proxyRole',
    'Caregiver, proxy, interpreter or communication preferences',
  ),
  _field('visitCourse', 'Onset and course'),
  _field('symptomLocation', 'Location, laterality and character'),
  _field('impact', 'Severity and functional impact'),
  _field('triggers', 'Pattern, aggravating and relieving factors'),
  _field(
    'associatedSymptoms',
    'Reported associated symptoms',
    vocabulary: symptomVocabulary,
  ),
  _field(
    'negativeSymptoms',
    'Symptoms explicitly denied',
    vocabulary: symptomVocabulary,
  ),
  _field(
    'targetedReview',
    'Targeted review of systems',
    vocabulary: symptomVocabulary,
  ),
  _field('priorEpisodes', 'Prior episodes, actions and response'),
  _field('relevantContext', 'Pertinent context and exposures'),
  _field('patientPriority', 'Patient priorities and goals'),
  _field('priorResult', 'Prior results reviewed'),
  _field('conditionsAndHistory', 'Relevant conditions and procedures'),
  _field('familyHistory', 'Relevant family history'),
  _field('socialContext', 'Relevant social and functional context'),
  _field(
    'medicationReconciliation',
    'Medication reconciliation',
    options: _reviewOptions,
  ),
  _field('medicationDetails', 'Medication reconciliation details'),
  _field(
    'allergyReconciliation',
    'Allergy review',
    options: const [..._reviewOptions, 'No known allergies after review'],
  ),
  _field('allergyDetails', 'Allergy and reaction details'),
  _field(
    'telehealthLocation',
    'Remote visit location and callback arrangement',
  ),
];

const _examSystems = [
  ('respiratory', 'Respiratory'),
  ('cardiovascular', 'Cardiovascular'),
  ('abdominal', 'Abdominal'),
  ('neurological', 'Neurological'),
  ('musculoskeletal', 'Musculoskeletal'),
  ('skin', 'Skin'),
  ('headAndNeck', 'Head and neck'),
  ('specialtyExam', 'Other specialty'),
];

final _exam = [
  _field(
    'examScope',
    'Examination scope',
    options: const [
      'Focused examination',
      'Comprehensive examination',
      'Limited examination',
      'Not examined',
      'Deferred',
    ],
  ),
  _field(
    'examModality',
    'Examination modality',
    options: const ['In person', 'Video', 'Audio only'],
  ),
  _field('examSource', 'Examination source and context'),
  _field(
    'generalAppearance',
    'General appearance and distress',
    vocabulary: examinationVocabulary,
  ),
  _field(
    'hydrationPerfusion',
    'Hydration, perfusion and colour',
    vocabulary: examinationVocabulary,
  ),
  _field(
    'peripheralFindings',
    'Peripheral swelling and lymph node findings',
    vocabulary: examinationVocabulary,
  ),
  for (final (key, label) in _examSystems) ...[
    _field(
      '${key}Scope',
      '$label examination scope',
      options: const [
        'Examined',
        'Limited examination',
        'Not examined',
        'Deferred',
        'Not indicated',
      ],
    ),
    _field(key, '$label findings', vocabulary: examinationVocabulary),
    _field(
      '${key}Laterality',
      '$label laterality',
      options: const ['Left', 'Right', 'Bilateral', 'Midline'],
    ),
  ],
  _field('examConsent', 'Consent and chaperone when applicable'),
  _field('examLimitations', 'Limitations and evaluations not performed'),
];

final _plan = [
  _field(
    'diagnosticCertainty',
    'Diagnostic certainty',
    options: const [
      'Symptom under evaluation',
      'Provisional diagnosis',
      'Established diagnosis',
      'Uncertain or deferred',
    ],
  ),
  _field('advice', 'Advice and decisions discussed'),
  _field('returnPrecautions', 'Return precautions and patient understanding'),
  _field('followUp', 'Follow-up action and reason'),
  _field('followUpOwner', 'Follow-up owner'),
  _field('followUpDate', 'Follow-up due date'),
  _field('note', 'Additional clinical note'),
];

class ConsultationFields extends StatelessWidget {
  const ConsultationFields({
    super.key,
    required this.document,
    required this.editable,
    required this.onChanged,
  });

  final ConsultationDocument document;
  final bool editable;
  final ValueChanged<ConsultationDocument> onChanged;

  @override
  Widget build(BuildContext context) {
    final knownKeys = {
      for (final spec in [..._history, ..._exam, ..._plan]) spec.key,
      'legacy-note',
    };
    final additional = [
      for (final field in document.fields)
        if (!knownKeys.contains(field.key)) _field(field.key, field.label),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (editable)
          DropdownButtonFormField<ConsultationTemplate>(
            // Re-create the state when an authorized saved template loads.
            key: ValueKey(document.template),
            initialValue: document.template,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Consultation template',
            ),
            items: [
              for (final template in ConsultationTemplate.values)
                DropdownMenuItem(value: template, child: Text(template.label)),
            ],
            onChanged: (template) {
              if (template != null) onChanged(document.withTemplate(template));
            },
          )
        else
          Text(document.template.label),
        if (editable)
          Padding(
            padding: EdgeInsets.only(top: context.wumiDimens.sm),
            child: Text(switch (document.template) {
              ConsultationTemplate.acute =>
                'Record the timing, course and impact of the concern.',
              ConsultationTemplate.chronic =>
                'Review interval change, medicines, outside results and goals.',
              ConsultationTemplate.pediatric =>
                'Distinguish the child’s account from the caregiver’s account.',
              ConsultationTemplate.telehealth =>
                'Confirm location and callback arrangements. Document the limits of remote examination.',
              ConsultationTemplate.dental =>
                'Record relevant history here and confirm detailed findings in the dental workspace.',
            }),
          ),
        _section(context, 'History', _history),
        _section(context, 'Examination', _exam),
        _section(context, 'Advice and follow-up', _plan),
        if (additional.isNotEmpty)
          _section(context, 'Additional documentation', additional),
        if (document.valueOf('legacy-note') case final String legacy)
          ListTile(
            title: const Text('Prior narrative note'),
            subtitle: Text(legacy),
          ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, List<_FieldSpec> specs) {
    final fields = editable
        ? specs
        : specs.where((spec) => document.valueOf(spec.key) != null).toList();
    if (fields.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      key: PageStorageKey(title),
      title: Text(title),
      maintainState: true,
      childrenPadding: EdgeInsets.only(bottom: context.wumiDimens.sm),
      children: [
        for (final spec in fields)
          Padding(
            padding: EdgeInsets.only(bottom: context.wumiDimens.sm),
            child: _input(spec),
          ),
      ],
    );
  }

  Widget _input(_FieldSpec spec) {
    final value = document.valueOf(spec.key);
    if (!editable) {
      return ListTile(title: Text(spec.label), subtitle: Text(value!));
    }
    if (spec.options.isNotEmpty) {
      return DropdownButtonFormField<String>(
        key: ValueKey((spec.key, value)),
        initialValue: value ?? '',
        isExpanded: true,
        decoration: InputDecoration(labelText: spec.label),
        items: [
          const DropdownMenuItem(value: '', child: Text('Not documented')),
          for (final option in spec.options)
            DropdownMenuItem(value: option, child: Text(option)),
          if (value != null && !spec.options.contains(value))
            DropdownMenuItem(value: value, child: Text(value)),
        ],
        onChanged: (next) {
          if (next != null) {
            onChanged(document.withField(spec.key, spec.label, next));
          }
        },
      );
    }
    return _ClinicalTextField(
      key: ValueKey(spec.key),
      label: spec.label,
      value: value ?? '',
      vocabulary: spec.vocabulary,
      onChanged: (next) =>
          onChanged(document.withField(spec.key, spec.label, next)),
    );
  }
}

class _ClinicalTextField extends StatefulWidget {
  const _ClinicalTextField({
    super.key,
    required this.label,
    required this.value,
    required this.vocabulary,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> vocabulary;
  final ValueChanged<String> onChanged;

  @override
  State<_ClinicalTextField> createState() => _ClinicalTextFieldState();
}

class _ClinicalTextFieldState extends State<_ClinicalTextField> {
  late final _controller = TextEditingController(text: widget.value);
  var _completions = const <ClinicalCompletion>[];
  TextEditingValue? _beforeCompletion;

  @override
  void didUpdateWidget(_ClinicalTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.text = widget.value;
      _completions = const [];
      _beforeCompletion = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _typed(String text) {
    setState(() {
      _beforeCompletion = null;
      _completions = clinicalCompletions(
        text,
        _controller.selection.extentOffset,
        widget.vocabulary,
      );
    });
    widget.onChanged(text);
  }

  void _insert(ClinicalCompletion suggestion) {
    final value = _controller.value;
    final cursor = value.selection.extentOffset;
    if (!value.selection.isCollapsed ||
        !clinicalCompletions(value.text, cursor, widget.vocabulary).any(
          (match) =>
              match.start == suggestion.start &&
              match.label == suggestion.label,
        )) {
      setState(() => _completions = const []);
      return;
    }
    final text = value.text.replaceRange(
      suggestion.start,
      cursor,
      suggestion.label,
    );
    if (text.length > ConsultationDocument.maxFieldLength) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: suggestion.start + suggestion.label.length,
      ),
    );
    setState(() {
      _beforeCompletion = value;
      _completions = const [];
    });
    widget.onChanged(text);
  }

  void _undo() {
    final previous = _beforeCompletion;
    if (previous == null) return;
    _controller.value = previous;
    setState(() => _beforeCompletion = null);
    widget.onChanged(previous.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        controller: _controller,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(labelText: widget.label),
        inputFormatters: [
          LengthLimitingTextInputFormatter(ConsultationDocument.maxFieldLength),
        ],
        onChanged: _typed,
      ),
      if (_completions.isNotEmpty)
        Wrap(
          spacing: context.wumiDimens.xs,
          children: [
            for (final suggestion in _completions)
              TextButton(
                onPressed: () => _insert(suggestion),
                child: Text('Complete as ${suggestion.label}'),
              ),
          ],
        ),
      if (_beforeCompletion != null)
        TextButton(onPressed: _undo, child: const Text('Undo completion')),
    ],
  );
}
