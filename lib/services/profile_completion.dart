import 'package:cloud_firestore/cloud_firestore.dart';

import 'profile_about.dart';
import 'profile_completed_at_policy.dart';
import 'profile_photo.dart';
import 'user_interests.dart';

/// Perfil obrigatório para usar o app: foto + bio (`about`) + ≥1 interesse.
class ProfileCompletion {
  ProfileCompletion._();

  static bool hasPhoto(Map<String, dynamic>? data) =>
      ProfilePhoto.hasPhoto(data);

  static bool hasBio(Map<String, dynamic>? data) {
    if (data == null) return false;
    return ProfileAbout.clamp((data['about'] ?? '').toString()).isNotEmpty;
  }

  static bool hasInterest(Map<String, dynamic>? data) =>
      UserInterests.fromUserData(data).isNotEmpty;

  static bool hasLanguage(Map<String, dynamic>? data) {
    if (data == null) return false;
    final languages = (data['languages'] ?? '').toString().trim();
    final native = (data['nativeLanguage'] ?? '').toString().trim();
    return languages.isNotEmpty || native.isNotEmpty;
  }

  static bool isComplete(Map<String, dynamic>? data) =>
      hasPhoto(data) && hasBio(data) && hasInterest(data);

  /// Ainda não passou pelo Completar perfil (flag ou doc vazio).
  static bool needsInitialCompletion(Map<String, dynamic>? data) =>
      data == null || data['profileComplete'] != true;

  /// Já completou uma vez, mas falta foto, bio ou interesse (conta antiga /
  /// foto rejeitada).
  static bool needsRepair(Map<String, dynamic>? data) =>
      !needsInitialCompletion(data) && !isComplete(data);

  static bool needsCountrySetup(Map<String, dynamic>? data) {
    if (data == null) return true;
    final home = (data['homeCountryCode'] ?? '').toString().trim();
    return home.isEmpty || data['countryLocked'] != true;
  }

  static bool hasName(Map<String, dynamic>? data) {
    if (data == null) return false;
    return (data['name'] ?? '').toString().trim().isNotEmpty;
  }

  static num? _asNum(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw;
    return num.tryParse(raw.toString().trim());
  }

  /// Sem país travado, cidade ou lat/lng canônicos válidos.
  /// Espelha a regra de [UserLocationScope.hasCompleteProfileLocation].
  static bool needsCitySetup(Map<String, dynamic>? data) {
    if (needsCountrySetup(data)) return true;
    final city = (data!['cityName'] ?? '').toString().trim();
    if (city.isEmpty) return true;
    final lat = _asNum(data['cityLat'] ?? data['lat']);
    final lng = _asNum(data['cityLng'] ?? data['lng']);
    if (lat == null || lng == null) return true;
    if (lat == 0 && lng == 0) return true;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return true;
    return false;
  }

  static bool missingPhoto(Map<String, dynamic>? data) => !hasPhoto(data);
  static bool missingBio(Map<String, dynamic>? data) => !hasBio(data);
  static bool missingInterest(Map<String, dynamic>? data) => !hasInterest(data);

  /// Depois da cidade: falta foto ou nome para entrar no app.
  static bool needsPhotoNameSetup(Map<String, dynamic>? data) =>
      !hasPhoto(data) || !hasName(data);

  /// Chave l10n do texto "Para continuar usando o Remdy…", conforme o que falta.
  static String bodyKey({
    required bool needPhoto,
    required bool needBio,
    required bool needInterest,
  }) {
    if (needPhoto && needBio && needInterest) {
      return 'profile_complete_body_all';
    }
    if (needPhoto && needBio) return 'profile_complete_body_photo_bio';
    if (needPhoto && needInterest) {
      return 'profile_complete_body_photo_interest';
    }
    if (needBio && needInterest) return 'profile_complete_body_bio_interest';
    if (needPhoto) return 'profile_complete_body_photo';
    if (needBio) return 'profile_complete_body_bio';
    if (needInterest) return 'profile_complete_body_interest';
    return 'profile_complete_body_all';
  }

  static String bodyKeyFromData(Map<String, dynamic>? data) => bodyKey(
        needPhoto: missingPhoto(data),
        needBio: missingBio(data),
        needInterest: missingInterest(data),
      );

  /// Null se o salvamento pode seguir; senão a chave l10n do erro.
  static String? validateForSave({
    required String photoUrl,
    required String about,
    required List<String> interests,
  }) {
    if (!hasPhoto({'photoUrl': photoUrl})) return 'profile_photo_required';
    if (ProfileAbout.clamp(about).isEmpty) return 'profile_bio_required';
    if (UserInterests.sanitize(interests).isEmpty) {
      return 'profile_interest_required';
    }
    return null;
  }

  /// Payload de correção: só os campos que faltavam + `profileComplete`.
  static Map<String, dynamic> repairPayload({
    required bool needPhoto,
    String photoUrl = '',
    required bool needBio,
    String about = '',
    required bool needInterest,
    List<String> interests = const [],
    bool needName = false,
    String name = '',
  }) {
    final out = <String, dynamic>{'profileComplete': true};
    if (needPhoto) {
      final url = photoUrl.trim();
      out['photoUrl'] = url;
      out['profilePhotoUrl'] = url;
    }
    if (needBio) {
      out['about'] = ProfileAbout.clamp(about);
    }
    if (needInterest) {
      out['interests'] = UserInterests.sanitize(interests);
    }
    if (needName) {
      out['name'] = name.trim();
    }
    return out;
  }

  /// Campos do reparo que o Editar perfil / UserInterests.save já espelham
  /// em publicUsers. Não inclui e-mail, data de nascimento nem flags privadas.
  static const List<String> publicMirrorKeys = [
    'interests',
    'about',
    'photoUrl',
    'profilePhotoUrl',
    'profileComplete',
    'name',
    'updatedAt',
  ];

  static Map<String, dynamic> publicMirrorFromRepair(
    Map<String, dynamic> payload,
  ) {
    return {
      for (final k in publicMirrorKeys)
        if (payload.containsKey(k)) k: payload[k],
    };
  }

  /// Grava o reparo em users e publicUsers no mesmo batch (merge).
  static Future<void> persistRepair(
    String uid,
    Map<String, dynamic> payload, {
    FirebaseFirestore? db,
  }) async {
    final fs = db ?? FirebaseFirestore.instance;
    final data = Map<String, dynamic>.from(payload);
    data['updatedAt'] = FieldValue.serverTimestamp();
    final existing = (await fs.collection('users').doc(uid).get()).data() ?? {};
    ProfileCompletedAtPolicy.applyFirstCompletionTimestamp(
      payload: data,
      existingUserData: existing,
      serverTimestamp: data['updatedAt'] as FieldValue,
    );
    final public = publicMirrorFromRepair(data);
    final batch = fs.batch();
    batch.set(fs.collection('users').doc(uid), data, SetOptions(merge: true));
    batch.set(
      fs.collection('publicUsers').doc(uid),
      public,
      SetOptions(merge: true),
    );
    await batch.commit();
  }
}

/// Próxima tela depois da idade (AuthGate / Splash).
/// `initialCompletion` e `repairCompletion` ficam só por compatibilidade
/// com testes antigos; o gate novo não os devolve. Bio e interesses não
/// bloqueiam a entrada (vão no Completar perfil por ação). Foto e nome
/// são pedidos logo depois da cidade, antes de entrar no app.
enum ProfileAccessStep {
  age,
  citySetup,
  photoNameSetup,
  initialCompletion,
  repairCompletion,
  ready,
}

class ProfileAccessGate {
  ProfileAccessGate._();

  static ProfileAccessStep next({
    required bool ageVerified,
    Map<String, dynamic>? data,
  }) {
    if (!ageVerified) return ProfileAccessStep.age;
    if (ProfileCompletion.needsCitySetup(data)) {
      return ProfileAccessStep.citySetup;
    }
    if (ProfileCompletion.needsPhotoNameSetup(data)) {
      return ProfileAccessStep.photoNameSetup;
    }
    return ProfileAccessStep.ready;
  }
}
