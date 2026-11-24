import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../l10n/app_texts.dart';
import '../pages/require_profile_completion_page.dart';
import '../pages/welcome_choice_page.dart';
import 'profile_completion.dart';
import 'welcome_choice.dart';

/// Motivo do Completar perfil (abre por cima do app, com volta).
enum ProfileActionKind { dm, groupSend, eventCreate }

/// Foto, bio, interesses (e nome se vazio) exigidos para PV, envio em
/// grupo/sala e criação de evento. Ver e navegar ficam livres.
class ProfileActionGate {
  ProfileActionGate._();

  static String titleKey(ProfileActionKind kind) {
    switch (kind) {
      case ProfileActionKind.dm:
        return 'profile_needed_for_dm_title';
      case ProfileActionKind.groupSend:
        return 'profile_needed_for_group_send_title';
      case ProfileActionKind.eventCreate:
        return 'profile_needed_for_event_create_title';
    }
  }

  static String bodyKey(ProfileActionKind kind) {
    switch (kind) {
      case ProfileActionKind.dm:
        return 'profile_needed_for_dm_body';
      case ProfileActionKind.groupSend:
        return 'profile_needed_for_group_send_body';
      case ProfileActionKind.eventCreate:
        return 'profile_needed_for_event_create_body';
    }
  }

  static bool isReady(Map<String, dynamic>? data) {
    if (data == null) return false;
    if (data['profileComplete'] != true) return false;
    if (!ProfileCompletion.isComplete(data)) return false;
    if (!ProfileCompletion.hasName(data)) return false;
    return true;
  }

  /// Se o perfil já está pronto, devolve true. Senão abre a tela de
  /// completar (com volta) e devolve se a pessoa salvou.
  static Future<bool> ensure(
    BuildContext context, {
    required ProfileActionKind kind,
    FirebaseFirestore? db,
    User? user,
    Future<void> Function(String uid, Map<String, dynamic> payload)? onSave,
  }) async {
    final authUser = user ?? FirebaseAuth.instance.currentUser;
    if (authUser == null) return false;

    Map<String, dynamic>? data;
    try {
      final snap = await (db ?? FirebaseFirestore.instance)
          .collection('users')
          .doc(authUser.uid)
          .get();
      data = snap.data();
    } catch (_) {
      data = null;
    }
    if (isReady(data)) return true;
    if (!context.mounted) return false;

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RequireProfileCompletionPage(
          allowPop: true,
          titleKey: titleKey(kind),
          bodyKey: bodyKey(kind),
          initialData: data,
          uid: authUser.uid,
          onSave: onSave,
        ),
      ),
    );
    if (saved != true) return false;

    if (context.mounted &&
        WelcomeChoice.needsChoice({...?data, 'profileComplete': true})) {
      final ctx = context;
      await WelcomeChoiceDialog.show(
        ctx,
        onChoose: (blockDms) =>
            WelcomeChoice.complete(authUser.uid, blockDms: blockDms),
      );
    }
    return true;
  }

  /// Mensagem curta (para testes / logs) no idioma atual.
  static String titleText(ProfileActionKind kind, {AppTexts? texts}) =>
      (texts ?? AppTexts.current).get(titleKey(kind));
}
