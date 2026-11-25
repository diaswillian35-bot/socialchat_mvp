import 'package:cloud_firestore/cloud_firestore.dart';

import 'dm_block.dart';
import 'explore_only.dart';

/// Tela de boas-vindas do 1º acesso (uma vez por usuário):
/// users/{uid}.welcomeChoiceDone.
class WelcomeChoice {
  WelcomeChoice._();

  static const String field = 'welcomeChoiceDone';

  /// Mostra só para perfil completo que ainda não escolheu.
  static bool needsChoice(Map<String, dynamic>? data) =>
      data != null && data['profileComplete'] == true && data[field] != true;

  /// Grava a escolha e marca a flag.
  ///
  /// [blockDms] (2º cartão): perfil fica visível (`exploreOnly=false`) e
  /// liga "Bloquear mensagens privadas" (`DmBlock.save`), o mesmo campo
  /// do switch do Menu. O 1º cartão deixa DM aberta.
  static Future<void> complete(String uid, {required bool blockDms}) async {
    await ExploreOnly.setMode(uid, false);
    await DmBlock.save(uid, blocked: blockDms, allowExisting: false);
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      field: true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
