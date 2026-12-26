import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/data/widgets/widget_links.dart';

void main() {
  String? route(String uri) => widgetRoute(Uri.parse(uri));

  test('the three routes of the widgets', () {
    expect(route('brewari://widget/coffee/12'), '/coffee/12');
    expect(route('brewari://widget/scan'), '/scan');
    expect(route('brewari://widget/you/stats'), '/you/stats');
  });

  test('anything else only opens the app', () {
    for (final uri in [
      'brewari://widget/',
      'brewari://widget',
      'https://widget/scan',
      'brewari://other/scan',
      'brewari://widget/coffee/abc',
      'brewari://widget/coffee/-1',
      'brewari://widget/coffee/12/edit',
      'brewari://widget/coffee/99999999999999999999',
      'brewari://widget/settings',
      '',
    ]) {
      expect(route(uri), isNull, reason: uri);
    }
  });
}
