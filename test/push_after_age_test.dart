import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:socialchat_mvp/services/push_after_age.dart';

void main() {
  tearDown(PushAfterAge.resetForTest);

  test('registra uma vez por uid, mesmo com chamadas simultâneas', () async {
    final calls = <String>[];
    final gate = Completer<void>();
    PushAfterAge.debugStarter = (uid) async {
      calls.add(uid);
      await gate.future;
    };
    final a = PushAfterAge.ensure('u1');
    final b = PushAfterAge.ensure(' u1 ');
    gate.complete();
    await Future.wait([a, b]);
    await PushAfterAge.ensure('u1');
    expect(calls, ['u1']);
    expect(PushAfterAge.alreadyStarted('u1'), isTrue);
  });

  test('uid vazio não faz nada', () async {
    var called = false;
    PushAfterAge.debugStarter = (_) async => called = true;
    await PushAfterAge.ensure(null);
    await PushAfterAge.ensure('  ');
    expect(called, isFalse);
  });

  test('falha não marca como feito; tenta de novo depois', () async {
    var n = 0;
    PushAfterAge.debugStarter = (_) async {
      n++;
      if (n == 1) throw Exception('sem permissão');
    };
    await PushAfterAge.ensure('u2');
    expect(PushAfterAge.alreadyStarted('u2'), isFalse);
    await PushAfterAge.ensure('u2');
    expect(PushAfterAge.alreadyStarted('u2'), isTrue);
    expect(n, 2);
  });

  test('uids diferentes registram separado', () async {
    final calls = <String>[];
    PushAfterAge.debugStarter = (uid) async => calls.add(uid);
    await PushAfterAge.ensure('a');
    await PushAfterAge.ensure('b');
    expect(calls, ['a', 'b']);
  });
}
