/// Coffee producing countries (ISO 3166-1 alpha-2) used for origin picking,
/// search and filtering.
class Country {
  const Country(this.code, this.name, this.continent);
  final String code;
  final String name;
  final String continent;

  /// Regional indicator emoji built from the ISO code.
  String get flag => String.fromCharCodes(
        code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 0x41),
      );
}

const List<Country> coffeeCountries = [
  // Africa
  Country('BI', 'Burundi', 'Africa'),
  Country('CM', 'Cameroon', 'Africa'),
  Country('CD', 'DR Congo', 'Africa'),
  Country('ET', 'Ethiopia', 'Africa'),
  Country('KE', 'Kenya', 'Africa'),
  Country('MW', 'Malawi', 'Africa'),
  Country('RW', 'Rwanda', 'Africa'),
  Country('TZ', 'Tanzania', 'Africa'),
  Country('UG', 'Uganda', 'Africa'),
  Country('ZM', 'Zambia', 'Africa'),
  Country('ZW', 'Zimbabwe', 'Africa'),
  Country('CI', 'Ivory Coast', 'Africa'),
  Country('MG', 'Madagascar', 'Africa'),
  // Central America & Caribbean
  Country('CR', 'Costa Rica', 'Central America'),
  Country('SV', 'El Salvador', 'Central America'),
  Country('GT', 'Guatemala', 'Central America'),
  Country('HN', 'Honduras', 'Central America'),
  Country('MX', 'Mexico', 'Central America'),
  Country('NI', 'Nicaragua', 'Central America'),
  Country('PA', 'Panama', 'Central America'),
  Country('CU', 'Cuba', 'Central America'),
  Country('DO', 'Dominican Republic', 'Central America'),
  Country('HT', 'Haiti', 'Central America'),
  Country('JM', 'Jamaica', 'Central America'),
  Country('PR', 'Puerto Rico', 'Central America'),
  // South America
  Country('BO', 'Bolivia', 'South America'),
  Country('BR', 'Brazil', 'South America'),
  Country('CO', 'Colombia', 'South America'),
  Country('EC', 'Ecuador', 'South America'),
  Country('PE', 'Peru', 'South America'),
  Country('VE', 'Venezuela', 'South America'),
  // Asia & Oceania
  Country('CN', 'China', 'Asia'),
  Country('IN', 'India', 'Asia'),
  Country('ID', 'Indonesia', 'Asia'),
  Country('LA', 'Laos', 'Asia'),
  Country('MM', 'Myanmar', 'Asia'),
  Country('NP', 'Nepal', 'Asia'),
  Country('PH', 'Philippines', 'Asia'),
  Country('TH', 'Thailand', 'Asia'),
  Country('TL', 'Timor-Leste', 'Asia'),
  Country('VN', 'Vietnam', 'Asia'),
  Country('YE', 'Yemen', 'Asia'),
  Country('TW', 'Taiwan', 'Asia'),
  Country('PG', 'Papua New Guinea', 'Oceania'),
  Country('AU', 'Australia', 'Oceania'),
  Country('US', 'United States (Hawaii)', 'Oceania'),
];

final Map<String, Country> _byCode = {
  for (final c in coffeeCountries) c.code: c,
};

Country? countryByCode(String? code) =>
    code == null ? null : _byCode[code.toUpperCase()];

/// The country's name; "Unknown country" for a component without one.
String countryName(String? code) =>
    code == null ? 'Unknown country' : countryByCode(code)?.name ?? code;

/// Codes of countries whose name contains [query] (case insensitive).
List<String> countryCodesMatching(String query) {
  final q = query.trim().toLowerCase();
  if (q.length < 3) return const [];
  return [
    for (final c in coffeeCountries)
      if (c.name.toLowerCase().contains(q)) c.code,
  ];
}

/// Tries to detect a country from free text (e.g. Open Food Facts origins).
List<String> detectCountries(String text) {
  final lower = text.toLowerCase();
  return [
    for (final c in coffeeCountries)
      if (lower.contains(c.name.toLowerCase().split(' (').first)) c.code,
  ];
}
