import '../data/catalog/catalog_schema.g.dart' show Continent;
import '../l10n/l10n.dart';

export '../data/catalog/catalog_schema.g.dart' show Continent;

/// Coffee producing countries (ISO 3166-1 alpha-2) used for origin picking,
/// search and filtering.
class Country {
  const Country(this.code, this.en, this.ca, this.es, this.continent);
  final String code;
  final String en;
  final String ca;
  final String es;
  final Continent continent;

  String get name => inLanguage(en: en, ca: ca, es: es);

  /// Its name in every language of the app, to search by any of them.
  List<String> get names => [en, ca, es];

  /// Regional indicator emoji built from the ISO code.
  String get flag => String.fromCharCodes(
        code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 0x41),
      );
}

const List<Country> coffeeCountries = [
  // Africa
  Country('BI', 'Burundi', 'Burundi', 'Burundi', Continent.africa),
  Country('CM', 'Cameroon', 'Camerun', 'Camerún', Continent.africa),
  Country('CD', 'DR Congo', 'RD del Congo', 'RD del Congo', Continent.africa),
  Country('ET', 'Ethiopia', 'Etiòpia', 'Etiopía', Continent.africa),
  Country('KE', 'Kenya', 'Kenya', 'Kenia', Continent.africa),
  Country('MW', 'Malawi', 'Malawi', 'Malaui', Continent.africa),
  Country('RW', 'Rwanda', 'Ruanda', 'Ruanda', Continent.africa),
  Country('TZ', 'Tanzania', 'Tanzània', 'Tanzania', Continent.africa),
  Country('UG', 'Uganda', 'Uganda', 'Uganda', Continent.africa),
  Country('ZM', 'Zambia', 'Zàmbia', 'Zambia', Continent.africa),
  Country('ZW', 'Zimbabwe', 'Zimbàbue', 'Zimbabue', Continent.africa),
  Country('CI', 'Ivory Coast', "Costa d'Ivori", 'Costa de Marfil', Continent.africa),
  Country('MG', 'Madagascar', 'Madagascar', 'Madagascar', Continent.africa),
  // Central America & Caribbean
  Country('CR', 'Costa Rica', 'Costa Rica', 'Costa Rica', Continent.centralAmerica),
  Country('SV', 'El Salvador', 'El Salvador', 'El Salvador', Continent.centralAmerica),
  Country('GT', 'Guatemala', 'Guatemala', 'Guatemala', Continent.centralAmerica),
  Country('HN', 'Honduras', 'Hondures', 'Honduras', Continent.centralAmerica),
  Country('MX', 'Mexico', 'Mèxic', 'México', Continent.centralAmerica),
  Country('NI', 'Nicaragua', 'Nicaragua', 'Nicaragua', Continent.centralAmerica),
  Country('PA', 'Panama', 'Panamà', 'Panamá', Continent.centralAmerica),
  Country('CU', 'Cuba', 'Cuba', 'Cuba', Continent.centralAmerica),
  Country('DO', 'Dominican Republic', 'República Dominicana', 'República Dominicana', Continent.centralAmerica),
  Country('HT', 'Haiti', 'Haití', 'Haití', Continent.centralAmerica),
  Country('JM', 'Jamaica', 'Jamaica', 'Jamaica', Continent.centralAmerica),
  Country('PR', 'Puerto Rico', 'Puerto Rico', 'Puerto Rico', Continent.centralAmerica),
  // South America
  Country('BO', 'Bolivia', 'Bolívia', 'Bolivia', Continent.southAmerica),
  Country('BR', 'Brazil', 'Brasil', 'Brasil', Continent.southAmerica),
  Country('CO', 'Colombia', 'Colòmbia', 'Colombia', Continent.southAmerica),
  Country('EC', 'Ecuador', 'Equador', 'Ecuador', Continent.southAmerica),
  Country('PE', 'Peru', 'Perú', 'Perú', Continent.southAmerica),
  Country('VE', 'Venezuela', 'Veneçuela', 'Venezuela', Continent.southAmerica),
  // Asia & Oceania
  Country('CN', 'China', 'Xina', 'China', Continent.asia),
  Country('IN', 'India', 'Índia', 'India', Continent.asia),
  Country('ID', 'Indonesia', 'Indonèsia', 'Indonesia', Continent.asia),
  Country('LA', 'Laos', 'Laos', 'Laos', Continent.asia),
  Country('MM', 'Myanmar', 'Myanmar', 'Myanmar', Continent.asia),
  Country('NP', 'Nepal', 'Nepal', 'Nepal', Continent.asia),
  Country('PH', 'Philippines', 'Filipines', 'Filipinas', Continent.asia),
  Country('TH', 'Thailand', 'Tailàndia', 'Tailandia', Continent.asia),
  Country('TL', 'Timor-Leste', 'Timor Oriental', 'Timor Oriental', Continent.asia),
  Country('VN', 'Vietnam', 'Vietnam', 'Vietnam', Continent.asia),
  Country('YE', 'Yemen', 'Iemen', 'Yemen', Continent.asia),
  Country('TW', 'Taiwan', 'Taiwan', 'Taiwán', Continent.asia),
  Country('PG', 'Papua New Guinea', 'Papua Nova Guinea', 'Papúa Nueva Guinea', Continent.oceania),
  Country('AU', 'Australia', 'Austràlia', 'Australia', Continent.oceania),
  Country('US', 'United States (Hawaii)', 'Estats Units (Hawaii)', 'Estados Unidos (Hawái)', Continent.oceania),
];

final Map<String, Country> _byCode = {
  for (final c in coffeeCountries) c.code: c,
};

Country? countryByCode(String? code) =>
    code == null ? null : _byCode[code.toUpperCase()];

/// The country's name; "Unknown country" for a component without one.
String countryName(String? code) =>
    code == null ? l10n.unknownCountry : countryByCode(code)?.name ?? code;

/// Tries to detect a country from free text (e.g. an origins line).
List<String> detectCountries(String text) {
  final lower = text.toLowerCase();
  return [
    for (final c in coffeeCountries)
      if (lower.contains(c.en.toLowerCase().split(' (').first)) c.code,
  ];
}
