import 'package:flutter/material.dart';

import 'patient_access_models_and_repository.dart';

/// 360x640-safe fail-closed Symptom Navigation & Emergency Guidance screen.
class PatientSymptomCheckScreen extends StatefulWidget {
  const PatientSymptomCheckScreen({
    super.key,
    this.initialEvaluation,
    this.onEvaluate,
  });

  final SymptomRoutingEvaluation? initialEvaluation;
  final Future<SymptomRoutingEvaluation> Function(
    String category,
    List<String> redFlags,
  )? onEvaluate;

  @override
  State<PatientSymptomCheckScreen> createState() =>
      _PatientSymptomCheckScreenState();
}

class _PatientSymptomCheckScreenState extends State<PatientSymptomCheckScreen> {
  static const List<(String, String)> _redFlagOptions = <(String, String)>[
    ('chest_pain', 'Chest pain or pressure'),
    ('severe_dyspnea', 'Severe shortness of breath'),
    ('acute_neuro_deficit', 'Sudden weakness or slurred speech'),
    ('uncontrolled_bleeding', 'Uncontrolled bleeding'),
  ];

  String _category = 'general';
  final Set<String> _selectedFlags = <String>{};
  SymptomRoutingEvaluation? _evaluation;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _evaluation = widget.initialEvaluation;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final result = widget.onEvaluate != null
          ? await widget.onEvaluate!(
              _category,
              _selectedFlags.toList(growable: false),
            )
          : SymptomRoutingEvaluation(
              status: 'protocol_not_approved',
              staffedRouteAvailable: false,
              redFlagDetected: _selectedFlags.isNotEmpty,
              emergencyInstructions:
                  'If you have chest pain, severe shortness of breath, sudden weakness, uncontrolled bleeding, or altered consciousness, call emergency services or go to the nearest emergency department immediately.',
            );
      if (mounted) {
        setState(() => _evaluation = result);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final eval = _evaluation;

    return Scaffold(
      appBar: AppBar(title: const Text('Symptom check')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            color: colors.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Emergency guidance (always active)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    eval?.emergencyInstructions ??
                        'If you have chest pain, severe shortness of breath, sudden weakness, uncontrolled bleeding, or altered consciousness, call emergency services or go to the nearest emergency department immediately.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (eval != null && eval.isFailClosed)
            Card(
              color: colors.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Automated specialty routing is not approved for this facility. Seek emergency care if urgent, or book a primary-care review directly.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          if (eval != null && !eval.isFailClosed && eval.recommendedSpecialty != null)
            Card(
              color: colors.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Suggested pathway: ${eval.recommendedSpecialty}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Primary concern'),
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem(value: 'general', child: Text('General / primary care')),
              DropdownMenuItem(value: 'cardiology', child: Text('Heart or blood pressure')),
              DropdownMenuItem(value: 'respiratory', child: Text('Breathing or cough')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _category = v);
            },
          ),
          const SizedBox(height: 12),
          Text('Urgent warning signs', style: theme.textTheme.titleSmall),
          ..._redFlagOptions.map(
            (opt) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(opt.$2),
              value: _selectedFlags.contains(opt.$1),
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedFlags.add(opt.$1);
                  } else {
                    _selectedFlags.remove(opt.$1);
                  }
                });
              },
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? 'Checking…' : 'Check navigation'),
          ),
        ],
      ),
    );
  }
}

/// 360x640-safe Patient Feedback & Assisted Support screen.
class PatientFeedbackScreen extends StatefulWidget {
  const PatientFeedbackScreen({
    super.key,
    this.onSubmit,
  });

  final Future<void> Function(
    int rating,
    String feedbackText,
    bool assistedSupport,
  )? onSubmit;

  @override
  State<PatientFeedbackScreen> createState() => _PatientFeedbackScreenState();
}

class _PatientFeedbackScreenState extends State<PatientFeedbackScreen> {
  final TextEditingController _controller = TextEditingController();
  int _rating = 5;
  bool _assistedSupport = false;
  bool _submitted = false;
  bool _submitting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.length < 5 || _submitting) return;
    setState(() => _submitting = true);
    try {
      if (widget.onSubmit != null) {
        await widget.onSubmit!(_rating, text, _assistedSupport);
      }
      if (mounted) {
        setState(() => _submitted = true);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Feedback & support')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_submitted)
            Card(
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Encrypted feedback recorded. Small cohorts (< 5) are suppressed in facility summaries.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _rating,
            decoration: const InputDecoration(labelText: 'Experience rating (1–5)'),
            items: const <DropdownMenuItem<int>>[
              DropdownMenuItem(value: 5, child: Text('5 — Excellent')),
              DropdownMenuItem(value: 4, child: Text('4 — Good')),
              DropdownMenuItem(value: 3, child: Text('3 — Fair')),
              DropdownMenuItem(value: 2, child: Text('2 — Needs improvement')),
              DropdownMenuItem(value: 1, child: Text('1 — Poor')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _rating = v);
            },
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Request assisted support follow-up'),
            value: _assistedSupport,
            onChanged: (v) => setState(() => _assistedSupport = v == true),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Feedback details (min 5 chars)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? 'Submitting…' : 'Submit feedback'),
          ),
        ],
      ),
    );
  }
}
