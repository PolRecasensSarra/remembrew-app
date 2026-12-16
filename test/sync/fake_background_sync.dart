import 'package:remembrew/data/sync/background_sync.dart';

/// Notes what is asked of it.
class FakeBackgroundSync implements BackgroundSync {
  final calls = <String>[];

  @override
  Future<void> schedule(String uid) async => calls.add('schedule $uid');

  @override
  Future<void> cancel() async => calls.add('cancel');
}
