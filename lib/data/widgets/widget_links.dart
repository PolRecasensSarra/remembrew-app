/// The app route a home screen widget asks for with [uri], or null when it only
/// opens the app. Nothing outside this list ever reaches the router.
String? widgetRoute(Uri uri) {
  if (uri.scheme != 'remembrew' || uri.host != 'widget') return null;
  final path = uri.path;
  if (path == '/scan' || path == '/you/stats') return path;
  return _coffee.hasMatch(path) ? path : null;
}

final _coffee = RegExp(r'^/coffee/[0-9]{1,15}$');
