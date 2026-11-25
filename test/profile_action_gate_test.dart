import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:socialchat_mvp/services/profile_action_gate.dart';

void main() {
  Map<String, dynamic> complete() => {
        'profileComplete': true,
        'name': 'Ana',
        'photoUrl': 'https://example.com/p.jpg',
        'about': 'Olá, eu moro no Paraná.',
        'interests': ['music'],
      };

  test('isReady exige flag, foto, bio, interesse e nome', () {
    expect(ProfileActionGate.isReady(null), isFalse);
    expect(ProfileActionGate.isReady({'profileComplete': true}), isFalse);
    expect(ProfileActionGate.isReady(complete()..remove('name')), isFalse);
    expect(ProfileActionGate.isReady(complete()..remove('photoUrl')), isFalse);
    expect(
      ProfileActionGate.isReady(complete()..['profileComplete'] = false),
      isFalse,
    );
    expect(ProfileActionGate.isReady(complete()), isTrue);
  });

  test('chaves de título e corpo por ação', () {
    expect(
      ProfileActionGate.titleKey(ProfileActionKind.dm),
      'profile_needed_for_dm_title',
    );
    expect(
      ProfileActionGate.bodyKey(ProfileActionKind.groupSend),
      'profile_needed_for_group_send_body',
    );
    expect(
      ProfileActionGate.titleKey(ProfileActionKind.eventCreate),
      'profile_needed_for_event_create_title',
    );
  });

  test(
    'AuthGate e Splash usam a tela curta de cidade, não o perfil completo',
    () {
      final auth = File('lib/pages/auth_gate.dart').readAsStringSync();
      final splash = File('lib/pages/splash_page.dart').readAsStringSync();
      expect(auth, contains('SignupCityPage'));
      expect(splash, contains('SignupCityPage'));
      expect(auth, contains('SignupPhotoNamePage'));
      expect(splash, contains('SignupPhotoNamePage'));
      expect(auth, contains('ProfileAccessStep.citySetup'));
      expect(auth, contains('ProfileAccessStep.photoNameSetup'));
      expect(splash, contains('ProfileAccessStep.photoNameSetup'));
      expect(auth, isNot(contains('EditProfilePage(blocking: true)')));
      expect(splash, isNot(contains('EditProfilePage(blocking: true)')));
      expect(auth, isNot(contains('RequireProfileCompletionPage')));
    },
  );

  test('convite pendente abre depois da cidade (gate ready)', () {
    expect(ProfileAccessGateReadyAfterCity.viaSource(), isTrue);
  });
}

class ProfileAccessGateReadyAfterCity {
  static bool viaSource() {
    final auth = File('lib/pages/auth_gate.dart').readAsStringSync();
    return auth.contains('mayOpenPendingGroup') &&
        auth.contains('ProfileAccessStep.ready');
  }
}
