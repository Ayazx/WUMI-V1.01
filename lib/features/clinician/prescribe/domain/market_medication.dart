class MarketMedication {
  const MarketMedication({
    required this.id,
    required this.display,
    required this.formularyCode,
    required this.route,
    required this.registrationId,
    required this.sourceVersion,
    required this.selectionSignature,
  });

  final String id;
  final String display;
  final String formularyCode;
  final String route;
  final String registrationId;
  final String sourceVersion;
  final String selectionSignature;

  factory MarketMedication.fromJson(Map<dynamic, dynamic> json) {
    return MarketMedication(
      id: json['id'] as String,
      display: json['display'] as String,
      formularyCode: json['formulary_code'] as String,
      route: json['route'] as String,
      registrationId: json['registration_id'] as String,
      sourceVersion: json['source_version'] as String,
      selectionSignature: json['selection_signature'] as String,
    );
  }
}

class MarketMedicationSearch {
  const MarketMedicationSearch({
    required this.available,
    required this.products,
    this.authority,
    this.countryCode,
  });

  final bool available;
  final String? authority;
  final String? countryCode;
  final List<MarketMedication> products;

  factory MarketMedicationSearch.fromJson(Map<dynamic, dynamic> json) {
    if (json['status'] != 'verified' && json['status'] != 'unavailable') {
      throw const FormatException('Invalid medication catalog status');
    }
    final available = json['status'] == 'verified';
    final countryCode = json['country_code'] as String?;
    final products = json['products'] as List;
    if ((!available && products.isNotEmpty) ||
        products.any(
          (product) =>
              product is! Map || product['country_code'] != countryCode,
        )) {
      throw const FormatException('Invalid medication catalog products');
    }
    return MarketMedicationSearch(
      available: available,
      countryCode: countryCode,
      authority: json['authority'] as String?,
      products: products
          .cast<Map>()
          .map(MarketMedication.fromJson)
          .toList(growable: false),
    );
  }
}
