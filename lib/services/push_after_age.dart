import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'push_service.dart';

typedef PushAfterAgeStarter = Future<void> Function(String uid);

/// b60: pede a permissão de notificação e registra o token logo depois da
/// idade 18+ (antes do Completar perfil), reusando o fluxo do [PushService].
///
/// As regras de `users/{uid}/fcmTokens` exigem idade verificada; o
/// `confirmAdultAge` grava a verificação na transação antes de responder,
/// então chamar depois do `await` passa nas regras.
///
/// Idempotente por sessão e por uid: chamadas simultâneas compartilham o
/// mesmo Future. O `PushService.start` do MainShell continua igual (ele já
/// tolera ser chamado de novo: listeners só uma vez, token gravado com merge).
class PushAfterAge {
  PushAfterAge._();

  static final Set<String> _done = <String>{};
  static final Map<String, Future<void>> _inFlight = <String, Future<void>>{};

  /// Só para testes: substitui `PushService.init` + `PushService.start`.
  @visibleForTesting
  static PushAfterAgeStarter? debugStarter;

  static bool alreadyStarted(String uid) => _done.contains(uid.trim());

  static Future<void> ensure(String? uid) {
    final id = (uid ?? '').trim();
    if (id.isEmpty || _done.contains(id)) return Future<void>.value();
    final running = _inFlight[id];
    if (running != null) return running;
    final future = _run(id);
    _inFlight[id] = future;
    return future;
  }

  static Future<void> ensureForCurrentUser() =>
      ensure(FirebaseAuth.instance.currentUser?.uid);

  static Future<void> _run(String uid) async {
    try {
      final starter = debugStarter;
      if (starter != null) {
        await starter(uid);
      } else {
        await PushService.init();
        await PushService.start(uid);
      }
      _done.add(uid);
    } catch (_) {
      // Sem token agora: o MainShell tenta de novo depois do perfil.
    } finally {
      _inFlight.remove(uid);
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _done.clear();
    _inFlight.clear();
    debugStarter = null;
  }
}
