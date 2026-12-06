/// The versioned, encrypted consultation document shared with the web app.
///
/// Fields contain the clinician's recorded text. Status and laterality are
/// expressed in the displayed text and never inferred from an empty value.
enum ConsultationTemplate {
  acute('acute-gp', 'Acute GP visit'),
  chronic('chronic-followup', 'Chronic follow-up'),
  pediatric('pediatric', 'Pediatric visit'),
  telehealth('telehealth', 'Telehealth visit'),
  dental('dental-focused', 'Focused dental visit');

  const ConsultationTemplate(this.code, this.label);
  final String code;
  final String label;

  static ConsultationTemplate fromCode(Object? code) =>
      values.firstWhere((template) => template.code == code);
}

class ConsultationField {
  const ConsultationField(this.key, this.label, this.value);

  final String key;
  final String label;
  final String value;

  Map<String, String> toJson() => {'key': key, 'label': label, 'value': value};

  factory ConsultationField.fromJson(Map<String, dynamic> json) =>
      ConsultationField(
        json['key'] as String,
        json['label'] as String,
        json['value'] as String,
      );
}

class ConsultationDocument {
  const ConsultationDocument({
    this.template = ConsultationTemplate.acute,
    this.fields = const [],
  });

  final ConsultationTemplate template;
  final List<ConsultationField> fields;

  static const version = 1;
  static const maxFieldLength = 6000;

  String? valueOf(String key) {
    for (final field in fields) {
      if (field.key == key) return field.value;
    }
    return null;
  }

  ConsultationDocument withTemplate(ConsultationTemplate next) =>
      ConsultationDocument(template: next, fields: fields);

  ConsultationDocument withField(String key, String label, String value) {
    final index = fields.indexWhere((field) => field.key == key);
    final next = [...fields];
    if (value.trim().isEmpty) {
      if (index != -1) next.removeAt(index);
    } else {
      final field = ConsultationField(key, label, value);
      if (index == -1) {
        next.add(field);
      } else {
        next[index] = field;
      }
    }
    return ConsultationDocument(
      template: template,
      fields: List.unmodifiable(next),
    );
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'template': template.code,
    'fields': fields.map((field) => field.toJson()).toList(growable: false),
  };

  factory ConsultationDocument.fromJson(Map<String, dynamic> json) {
    if (json['version'] != version) {
      throw const FormatException('Consultation version');
    }
    return ConsultationDocument(
      template: ConsultationTemplate.fromCode(json['template']),
      fields: List.unmodifiable(
        (json['fields'] as List).map(
          (field) => ConsultationField.fromJson(
            Map<String, dynamic>.from(field as Map),
          ),
        ),
      ),
    );
  }
}
