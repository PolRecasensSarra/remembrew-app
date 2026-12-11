import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/data/auth/auth_service.dart';
import 'package:remembrew/data/photo_storage.dart';
import 'package:remembrew/domain/account.dart';

void main() {
  test('Firebase codes become messages the user understands', () {
    const codes = {
      'weak-password': AuthProblem.weakPassword,
      'invalid-email': AuthProblem.invalidEmail,
      'invalid-credential': AuthProblem.wrongCredentials,
      'wrong-password': AuthProblem.wrongCredentials,
      'email-already-in-use': AuthProblem.emailInUse,
      'account-exists-with-different-credential': AuthProblem.linkNeeded,
      'too-many-requests': AuthProblem.tooManyRequests,
      'network-request-failed': AuthProblem.offline,
      'user-disabled': AuthProblem.accountGone,
      'user-not-found': AuthProblem.accountGone,
      'something-new': AuthProblem.unknown,
    };
    for (final MapEntry(:key, :value) in codes.entries) {
      expect(AuthProblem.fromCode(key), value, reason: key);
    }
    expect(AuthProblem.weakPassword.message, contains('10'));
    expect(const AuthFailure(AuthProblem.offline).toString(), 'AuthFailure(offline)');
  });

  test('accounts are equal when nothing the app shows changed', () {
    const a = SignedInAccount(uid: '1', email: 'a@b.c', providers: {'password'});
    const same = SignedInAccount(uid: '1', email: 'a@b.c', providers: {'password'});
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    expect(a.hasPassword, isTrue);
    expect(
        a,
        isNot(const SignedInAccount(
            uid: '1', email: 'a@b.c', emailVerified: true, providers: {'password'})));
    expect(a,
        isNot(const SignedInAccount(uid: '1', email: 'a@b.c', providers: {'google.com'})));
  });

  test('photos of an account go in its own folder', () async {
    final docs = Directory.systemTemp.createTempSync('remembrew_photos_');
    final before = PhotoStorage.documentsDirectory;
    addTearDown(() {
      PhotoStorage.documentsDirectory = before;
      PhotoStorage.accountFolder = null;
      docs.deleteSync(recursive: true);
    });
    PhotoStorage.documentsDirectory = () async => docs;

    PhotoStorage.accountFolder = 'u1';
    final mine = await PhotoStorage.saveBytes(Uint8List.fromList([1]));
    expect(p.dirname(mine), p.join(docs.path, 'photos', 'u1'));

    PhotoStorage.accountFolder = null;
    final shared = await PhotoStorage.saveBytes(Uint8List.fromList([1]));
    expect(p.basename(p.dirname(shared)), 'photos');
  });
}
