import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../common/widgets.dart';

/// Writes the library as a JSON file and offers to share it.
Future<void> exportBackup(BuildContext context, WidgetRef ref) async {
  try {
    final dir = await getTemporaryDirectory();
    final file = await ref.read(backupServiceProvider).writeBackupFile(dir);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: 'Remembrew backup',
    ));
  } catch (e) {
    if (context.mounted) showAppMessage(context, 'Export failed: $e', icon: Icons.error_outline);
  }
}
