import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String src(String path) => File(path).readAsStringSync();
  Map<String, dynamic> load(String code) =>
      jsonDecode(File('lib/l10n/$code.json').readAsStringSync())
          as Map<String, dynamic>;

  test('login esconde o campo atrás do link Tenho um convite', () {
    final s = src('lib/pages/login_page.dart');
    expect(s, contains("t.get('have_invite')"));
    expect(s, contains("Key('have_invite_link')"));
    expect(s, contains('_showInviteField'));
  });

  test('foto alheia em tela cheia reusa PlacePhotoViewer', () {
    final s = src('lib/pages/public_profile_page.dart');
    expect(s, contains('showPlacePhotoViewer'));
    expect(s, contains("Key('public_profile_photo')"));
    expect(s, contains('placeSafeImageUrl'));
  });

  test('descoberta exige profileComplete e idade no helper', () {
    final s = src('lib/services/user_location_scope.dart');
    expect(s, contains("data['profileComplete'] != true"));
    expect(s, contains("data['ageVerificationStatus'] != 'verified'"));
    expect(s, contains('hasCompleteProfileLocation(viewer)'));
  });

  test(
    'chaves novas existem nos 5 idiomas; pt-PT tem photos e tap_to_open',
    () {
      const keys = [
        'signup_city_title',
        'signup_city_body',
        'signup_country_not_open',
        'profile_needed_for_dm_title',
        'profile_needed_for_dm_body',
        'profile_needed_for_group_send_title',
        'profile_needed_for_group_send_body',
        'profile_needed_for_event_create_title',
        'profile_needed_for_event_create_body',
        'have_invite',
      ];
      for (final code in ['pt-BR', 'pt-PT', 'en', 'es', 'fr']) {
        final m = load(code);
        for (final k in keys) {
          expect(m[k], isA<String>(), reason: '$code.$k');
          expect((m[k] as String).trim(), isNotEmpty, reason: '$code.$k vazio');
        }
      }
      expect(load('pt-PT')['photos'], 'Fotografias');
      expect(load('pt-PT')['tap_to_open'], 'Toque para abrir');
      expect(
        load('pt-PT')['signup_city_title'],
        isNot(load('pt-BR')['signup_city_title']),
      );
    },
  );

  test('regras: PV exige profileComplete; mensagem em grupo não', () {
    final rules = src('firestore.rules');
    expect(rules, contains('function profileComplete()'));
    // Conversas e mensagens de PV.
    expect(rules, contains('allow create: if profileComplete()'));
    expect(
      rules,
      contains(RegExp(
        r'match /conversations/\{cid\}[\s\S]*?allow create: if profileComplete\(\)',
      )),
    );
    expect(
      rules,
      contains(RegExp(
        r'allow create: if profileComplete\(\)\s*&& isParticipantById',
      )),
    );
    // Mensagem em grupo: só signedIn (18+), sem profileComplete.
    final start = rules.indexOf('function isValidMessageCreate()');
    expect(start, greaterThan(0));
    final end = rules.indexOf('allow create: if isValidMessageCreate()', start);
    final groupCreate = rules.substring(start, end);
    expect(groupCreate, contains('return signedIn()'));
    expect(groupCreate, isNot(contains('profileComplete()')));
  });
}
