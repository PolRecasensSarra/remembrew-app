import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/env.dart';

void main() {
  test('each flavor has its own environment', () {
    expect(AppEnv.fromFlavor('dev'), AppEnv.dev);
    expect(AppEnv.fromFlavor('prod'), AppEnv.prod);
  });

  test('without a known flavor there is no backend', () {
    for (final flavor in [null, '', 'staging']) {
      expect(AppEnv.fromFlavor(flavor), AppEnv.none);
    }
    expect(AppEnv.none.hasBackend, isFalse);
  });

  test('backends are https and never shared between dev and prod', () {
    for (final env in [AppEnv.dev, AppEnv.prod]) {
      expect(env.hasBackend, isTrue);
      expect(Uri.parse(env.apiBase).scheme, 'https');
      expect(Uri.parse(env.contentBase).scheme, 'https');
      expect(env.apiBase, contains('-${env.name}.'));
      expect(env.contentBase, contains('-${env.name}.'));
    }
  });
}
