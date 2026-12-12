import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/product_link.dart';

void main() {
  test('takes https links on a real domain', () {
    for (final ok in ['https://nomadcoffee.es', ' HTTPS://www.nomadcoffee.es/a?b=1 ']) {
      expect(parseProductLink(ok), isNotNull, reason: ok);
      expect(productLinkError(ok), isNull, reason: ok);
    }
  });

  test('refuses anything else', () {
    for (final bad in [
      'http://nomadcoffee.es',
      'nomadcoffee.es',
      'javascript:alert(1)',
      'https://',
      'https://localhost/x',
      'https://nomad coffee.es',
      'https://nomadcoffee.es/${'x' * 500}',
    ]) {
      expect(parseProductLink(bad), isNull, reason: bad);
      expect(productLinkError(bad), isNotNull, reason: bad);
    }
  });

  test('an empty link is no link, not an error', () {
    expect(parseProductLink(null), isNull);
    expect(productLinkError('  '), isNull);
  });

  test('shows the site without www', () {
    expect(productLinkSite(Uri.parse('https://www.nomadcoffee.es/a')), 'nomadcoffee.es');
  });
}
