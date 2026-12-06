import 'intake_schema.dart';

/// Section keys in the frozen order (WAVE13-CONTRACTS.md §3.2), without `review`.
const List<String> kIntakeSections = <String>[
  'about_you', 'emergency_contact', 'allergies', 'medications', 'conditions',
  'procedures', 'hospital_stays', 'family_history', 'lifestyle', 'womens_health',
  'vaccinations', 'access_needs', 'care_preferences', 'documents',
];

/// A refusal the server would raise for a payload: the code and the key path.
class IntakeProblem {
  const IntakeProblem(this.code, this.path);

  final String code;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is IntakeProblem && other.code == code && other.path == path;

  @override
  int get hashCode => Object.hash(code, path);

  @override
  String toString() => '$code@$path';
}

class _Bad implements Exception {
  const _Bad(this.problem);
  final IntakeProblem problem;
}

Never _bad(String path, [String code = 'invalid_section_payload']) =>
    throw _Bad(IntakeProblem(code, path));

/// The client copy of `authz.intake_validate(section, payload)`: the same checks
/// in the same order, so the first problem reported here is the one the server
/// would raise. Returns null when the payload is valid. The server stays the
/// authority; this only lets the form point at the right field before a round
/// trip (and before queueing offline).
IntakeProblem? validateIntakeSection(String section, Map<String, dynamic> payload, {DateTime? today}) {
  try {
    _validate(section, payload, today ?? DateTime.now());
    return null;
  } on _Bad catch (e) {
    return e.problem;
  }
}

/// The fields an item may carry: the base fields plus its variant's fields.
Map<String, dynamic> intakeItemFields(String section, Map<String, dynamic> item) {
  final items = (kIntakeSchema[section] as Map)['items'] as Map?;
  if (items == null) return const {};
  final fields = Map<String, dynamic>.from(items['fields'] as Map);
  final keyField = items['key_field'] as String?;
  final variants = items['variants'] as Map?;
  if (keyField != null && variants != null) {
    final v = variants[item[keyField]];
    if (v is Map) fields.addAll(Map<String, dynamic>.from(v));
  }
  return fields;
}

void _validate(String section, Map<String, dynamic> payload, DateTime today) {
  final spec = kIntakeSchema[section] as Map?;
  if (spec == null) _bad(r'$', 'invalid_section');
  for (final k in payload.keys) {
    if (!const {'answers', 'items', 'complete'}.contains(k) || (k == 'items' && spec['items'] == null)) {
      _bad(k);
    }
  }
  if (payload.containsKey('complete') && payload['complete'] is! bool) _bad('complete');

  final answers = payload['answers'] ?? <String, dynamic>{};
  _checkObject('answers', Map<String, dynamic>.from(spec['answers'] as Map), answers, today);
  final status = (answers as Map)['status'];

  final items = payload['items'] ?? const <dynamic>[];
  if (items is! List) _bad('items');
  final itemsSpec = spec['items'] as Map?;
  if (itemsSpec != null && items.length > (itemsSpec['max'] as num)) _bad('items');

  final keys = <String>[];
  final ids = <String>[];
  for (var i = 0; i < items.length; i++) {
    final raw = items[i];
    if (raw is! Map) _bad('items[$i]');
    final item = Map<String, dynamic>.from(raw);
    var fields = Map<String, dynamic>.from(itemsSpec!['fields'] as Map);
    final keyField = itemsSpec['key_field'] as String?;
    if (keyField != null) {
      final key = item[keyField];
      final variants = itemsSpec['variants'] as Map?;
      if (key != null && variants != null && variants[key] is Map) {
        fields = intakeItemFields(section, item);
      }
      if (keys.contains(key)) _bad('items[$i].$keyField');
      if (key is String) keys.add(key);
    }
    _checkObject('items[$i]', fields, item, today);

    final id = item['id'];
    if (id != null) {
      if (ids.contains(id)) _bad('items[$i].id');
      ids.add(id as String);
    }
    if ((item['code_code'] == null) != (item['code_system'] == null)) _bad('items[$i].code_code');
    final display = item['display'];
    if (fields.containsKey('display') &&
        (display == null || (display as String).trim().isEmpty) &&
        !(section == 'vaccinations' && item['vaccine_key'] != 'other')) {
      if (item['code_code'] != null) {
        _bad('items[$i].display');
      } else {
        _bad('items[$i].display', 'uncoded_entry_requires_description');
      }
    }
    if (section == 'vaccinations' &&
        ((item['date_precision'] == 'day') != (item['administered_on'] != null) ||
            (item['date_precision'] == 'year') != (item['year'] != null))) {
      _bad('items[$i].date_precision');
    }
    if (section == 'womens_health' &&
        item['status'] != 'answered' &&
        (item['value_code'] ?? item['value_int'] ?? item['value_date']) != null) {
      _bad('items[$i].status');
    }
    if (section == 'conditions' &&
        item['treatment_completed'] != null &&
        item['condition_key'] != 'tuberculosis') {
      _bad('items[$i].treatment_completed');
    }
  }

  final statusValues = ((spec['answers'] as Map)['status'] as Map?)?['values'] as List?;
  if (statusValues != null && statusValues.contains('has_items')) {
    if ((status == 'has_items') != items.isNotEmpty) _bad('answers.status');
  }
  if (section == 'womens_health' && answers['applicable'] != 'yes' && items.isNotEmpty) {
    _bad('answers.applicable');
  }
  if (section == 'emergency_contact') {
    if (answers['none'] == true) {
      if ((answers['name'] ?? answers['phone'] ?? answers['relation']) != null) _bad('answers.none');
    } else if (answers['name'] == null || answers['phone'] == null) {
      _bad(answers['name'] != null ? 'answers.phone' : 'answers.name');
    }
  }
}

void _checkObject(String path, Map<String, dynamic> specs, Object? obj, DateTime today) {
  if (obj is! Map) _bad(path);
  for (final k in obj.keys) {
    if (!specs.containsKey(k)) _bad('$path.$k');
  }
  for (final e in specs.entries) {
    _checkField('$path.${e.key}', Map<String, dynamic>.from(e.value as Map), obj[e.key], today);
  }
}

void _checkField(String path, Map<String, dynamic> spec, Object? value, DateTime today) {
  final type = spec['type'] as String;
  if (value == null) {
    if (spec['required'] == true) _bad(path);
    return;
  }
  if (const {'text', 'enum', 'phone', 'uuid', 'past_date', 'recent_date'}.contains(type) && value is! String) {
    _bad(path);
  }
  switch (type) {
    case 'text':
      final text = value as String;
      final min = (spec['min'] as num?)?.toInt() ?? 1;
      if (text.trim().length < min || text.length > (spec['max'] as num)) _bad(path);
    case 'enum':
      if (!(spec['values'] as List).contains(value)) _bad(path);
    case 'phone':
      if (!RegExp(r'^\+?[0-9][0-9 ()-]{6,19}$').hasMatch(value as String)) _bad(path);
    case 'uuid':
      if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false)
          .hasMatch(value as String)) {
        _bad(path);
      }
    case 'bool':
      if (value is! bool) _bad(path);
    case 'int' || 'year':
      if (value is! num || value != value.truncate()) _bad(path);
      if (type == 'year' && (value < 1900 || value > today.year)) _bad(path);
      if (type == 'int' && (value < (spec['min'] as num) || value > (spec['max'] as num))) _bad(path);
    case 'past_date' || 'recent_date':
      final text = value as String;
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) _bad(path);
      final d = DateTime.tryParse(text);
      // DateTime.parse rolls 2026-02-31 over; the server's ::date cast refuses it.
      if (d == null || '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}' != text) {
        _bad(path);
      }
      final day = DateTime(today.year, today.month, today.day);
      if (d.isAfter(day) || d.isBefore(DateTime(1900)) ||
          (type == 'recent_date' && d.isBefore(day.subtract(const Duration(days: 366))))) {
        _bad(path);
      }
    case 'enum_array':
      if (value is! List || value.length > (spec['max'] as num)) _bad(path);
      final seen = <Object?>{};
      for (final el in value) {
        if (el is! String || !(spec['values'] as List).contains(el) || !seen.add(el)) _bad(path);
      }
    default:
      _bad(path);
  }
}
