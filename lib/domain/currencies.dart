import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// A currency that can be used as the default for purchase prices.
class Currency {
  const Currency(this.code, this.en, this.ca, this.es, this.countryCode);

  /// ISO 4217 code, e.g. `EUR`.
  final String code;

  final String en;
  final String ca;
  final String es;

  /// Its name in the language of the app, e.g. `Swiss franc`.
  String get name => inLanguage(en: en, ca: ca, es: es);

  /// ISO 3166-1 alpha-2 code of the main issuing area (`EU` for the euro).
  /// Empty when unknown, in which case [flag] is empty.
  final String countryCode;

  /// Regional indicator emoji built from [countryCode].
  String get flag => countryCode.isEmpty
      ? ''
      : String.fromCharCodes(
          countryCode.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 0x41),
        );

  /// Currency symbol as formatted by the locale-independent intl data.
  String get symbol => NumberFormat.simpleCurrency(name: code).currencySymbol;
}

const List<Currency> currencies = [
  Currency('EUR', 'Euro', 'Euro', 'Euro', 'EU'),
  Currency('USD', 'US dollar', 'Dòlar dels EUA', 'Dólar estadounidense', 'US'),
  Currency('GBP', 'British pound', 'Lliura esterlina', 'Libra esterlina', 'GB'),
  Currency('CHF', 'Swiss franc', 'Franc suís', 'Franco suizo', 'CH'),
  Currency('SEK', 'Swedish krona', 'Corona sueca', 'Corona sueca', 'SE'),
  Currency('NOK', 'Norwegian krone', 'Corona noruega', 'Corona noruega', 'NO'),
  Currency('DKK', 'Danish krone', 'Corona danesa', 'Corona danesa', 'DK'),
  Currency('PLN', 'Polish złoty', 'Zloty polonès', 'Esloti polaco', 'PL'),
  Currency('CZK', 'Czech koruna', 'Corona txeca', 'Corona checa', 'CZ'),
  Currency('HUF', 'Hungarian forint', 'Fòrint hongarès', 'Forinto húngaro', 'HU'),
  Currency('CAD', 'Canadian dollar', 'Dòlar canadenc', 'Dólar canadiense', 'CA'),
  Currency('AUD', 'Australian dollar', 'Dòlar australià', 'Dólar australiano', 'AU'),
  Currency('NZD', 'New Zealand dollar', 'Dòlar neozelandès', 'Dólar neozelandés', 'NZ'),
  Currency('JPY', 'Japanese yen', 'Ien japonès', 'Yen japonés', 'JP'),
  Currency('KRW', 'South Korean won', 'Won sud-coreà', 'Won surcoreano', 'KR'),
  Currency('CNY', 'Chinese yuan', 'Iuan xinès', 'Yuan chino', 'CN'),
  Currency('TWD', 'New Taiwan dollar', 'Dòlar taiwanès', 'Dólar taiwanés', 'TW'),
  Currency('HKD', 'Hong Kong dollar', 'Dòlar de Hong Kong', 'Dólar hongkonés', 'HK'),
  Currency('SGD', 'Singapore dollar', 'Dòlar de Singapur', 'Dólar singapurense', 'SG'),
  Currency('THB', 'Thai baht', 'Baht tailandès', 'Bat tailandés', 'TH'),
  Currency('IDR', 'Indonesian rupiah', 'Rupia indonèsia', 'Rupia indonesia', 'ID'),
  Currency('INR', 'Indian rupee', 'Rupia índia', 'Rupia india', 'IN'),
  Currency('AED', 'UAE dirham', 'Dírham dels Emirats', 'Dírham de los Emiratos', 'AE'),
  Currency('ZAR', 'South African rand', 'Rand sud-africà', 'Rand sudafricano', 'ZA'),
  Currency('KES', 'Kenyan shilling', 'Xíling kenyà', 'Chelín keniano', 'KE'),
  Currency('ETB', 'Ethiopian birr', 'Birr etíop', 'Bir etíope', 'ET'),
  Currency('MXN', 'Mexican peso', 'Peso mexicà', 'Peso mexicano', 'MX'),
  Currency('BRL', 'Brazilian real', 'Real brasiler', 'Real brasileño', 'BR'),
  Currency('COP', 'Colombian peso', 'Peso colombià', 'Peso colombiano', 'CO'),
  Currency('ARS', 'Argentine peso', 'Peso argentí', 'Peso argentino', 'AR'),
  Currency('CLP', 'Chilean peso', 'Peso xilè', 'Peso chileno', 'CL'),
  Currency('PEN', 'Peruvian sol', 'Sol peruà', 'Sol peruano', 'PE'),
  Currency('CRC', 'Costa Rican colón', 'Colón costa-riqueny', 'Colón costarricense', 'CR'),
  Currency('GTQ', 'Guatemalan quetzal', 'Quetzal guatemalenc', 'Quetzal guatemalteco', 'GT'),
];

/// Currencies offered at the top of the picker.
const List<String> commonCurrencyCodes = ['EUR', 'USD', 'GBP', 'CHF', 'JPY'];

/// Looks up a currency by code. Unknown codes (e.g. from an old backup) fall
/// back to a plain entry so they never crash the UI.
Currency currencyFor(String code) {
  for (final c in currencies) {
    if (c.code == code) return c;
  }
  return Currency(code, code, code, code, '');
}
