import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../l10n/l10n.dart';

/// Where problems with the app are written to.
const supportEmail = 'remembrew.coffeedb@gmail.com';

/// The phone and its Android ("Google Pixel 8 · Android 15"), or null where
/// the app cannot ask for it.
Future<String?> phoneName() async {
  try {
    return await const MethodChannel('remembrew/device').invokeMethod<String>('name');
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// The email the user finishes writing: the version and the phone go below,
/// so nobody has to look for them.
Uri problemEmail(PackageInfo app, String? phone) {
  final body = [
    '',
    '',
    '',
    '---',
    'Remembrew ${app.version} (${app.buildNumber})',
    ?phone,
  ].join('\r\n');
  // Not `queryParameters`: it writes spaces as "+", which email apps show.
  return Uri.parse(
    'mailto:$supportEmail'
    '?subject=${Uri.encodeComponent(l10n.problemSubject)}'
    '&body=${Uri.encodeComponent(body)}',
  );
}
