import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/widgets/widget_links.dart';

void main() {
  String? route(String uri) => widgetRoute(Uri.parse(uri));

  test('the three routes of the widgets', () {
    expect(route('remembrew://widget/coffee/12'), '/coffee/12');
    expect(route('remembrew://widget/scan'), '/scan');
    expect(route('remembrew://widget/you/stats'), '/you/stats');
  });

  test('anything else only opens the app', () {
    for (final uri in [
      'remembrew://widget/',
      'remembrew://widget',
      'https://widget/scan',
      'remembrew://other/scan',
      'remembrew://widget/coffee/abc',
      'remembrew://widget/coffee/-1',
      'remembrew://widget/coffee/12/edit',
      'remembrew://widget/coffee/99999999999999999999',
      'remembrew://widget/settings',
      '',
    ]) {
      expect(route(uri), isNull, reason: uri);
    }
  });
}
