import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:remembrew/core/providers.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Stands in for the phone: keeps what the app asks it to open.
class _FakePhone extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final asked = <(String, PreferredLaunchMode)>[];
  bool hasBrowser = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    asked.add((url, options.mode));
    return hasBrowser;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePhone phone;
  late Future<bool> Function(Uri) openLink;

  setUp(() {
    final before = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = before);
    UrlLauncherPlatform.instance = phone = _FakePhone();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // The real one, not an override: this is what runs on the phone.
    openLink = container.read(openLinkProvider);
  });

  test('asks the phone to open the exact page in its browser, outside the app', () async {
    const page = 'https://www.nomadcoffee.es/kiambu?size=250&lang=es';
    expect(await openLink(Uri.parse(page)), isTrue);
    expect(phone.asked, [(page, PreferredLaunchMode.externalApplication)]);
  });

  test('says so when the phone has no browser to open it', () async {
    phone.hasBrowser = false;
    expect(await openLink(Uri.parse('https://nomadcoffee.es')), isFalse);
  });
}
