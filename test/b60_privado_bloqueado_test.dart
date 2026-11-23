import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:socialchat_mvp/l10n/app_texts.dart';
import 'package:socialchat_mvp/pages/welcome_choice_page.dart';
import 'package:socialchat_mvp/widgets/explore_only_bar.dart';

Map<String, dynamic> _load(String code) =>
    jsonDecode(File('lib/l10n/$code.json').readAsStringSync())
        as Map<String, dynamic>;

String _src(String path) => File(path).readAsStringSync();

Widget _app(Widget child) => MaterialApp(
      home: child,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: const ColorScheme.light(primary: Color(0xFF313A5F)),
      ),
    );

void main() {
  final ptBr = _load('pt-BR');
  setUp(() => AppTexts.loadFromMap(ptBr, const Locale('pt', 'BR')));

  test('textos novos nos 5 idiomas', () {
    const keys = [
      'welcome_explore_title',
      'welcome_explore_info',
      'welcome_change_later',
      'dm_blocked_self_hint',
      'dm_blocked_meet_hint',
      'dm_blocked_unlock',
    ];
    for (final code in ['pt-BR', 'pt-PT', 'en', 'es', 'fr']) {
      final m = _load(code);
      final fallback = code == 'pt-PT' ? _load('pt-BR') : const <String, dynamic>{};
      for (final k in keys) {
        final v = (m[k] ?? fallback[k] ?? '').toString().trim();
        expect(v, isNotEmpty, reason: '$code $k');
      }
    }
    expect(ptBr['welcome_explore_title'], 'Bloquear mensagens privadas');
    expect(ptBr['dm_blocked_meet_hint'],
        'Seu privado está bloqueado. Para conhecer pessoas, desbloqueie.');
    expect(ptBr['dm_blocked_self_hint'],
        'Você está com o seu privado bloqueado. Para conversar, desbloqueie.');
    expect(ptBr['dm_blocked_unlock'], 'Desbloquear');
  });

  test('WelcomeChoice.complete grava dmBlocked e não exploreOnly', () {
    final s = _src('lib/services/welcome_choice.dart');
    expect(s, contains('ExploreOnly.setMode(uid, false)'));
    expect(s, contains('DmBlock.save(uid, blocked: blockDms, allowExisting: false)'));
    expect(s, isNot(contains('ExploreOnly.setMode(uid, exploreOnly)')));
    expect(s, isNot(contains('ExploreOnly.setMode(uid, blockDms)')));
  });

  test('filtros exploreOnly no app e no servidor permanecem', () {
    expect(_src('lib/services/user_location_scope.dart'),
        contains("data['exploreOnly'] == true"));
    expect(_src('firestore.rules'), contains('isExploreOnlyUser'));
    expect(_src('functions/user_search.js'),
        contains('userData.exploreOnly === true'));
    expect(_src('functions/send_dm_message_core.js'), contains('explore-only'));
  });

  test('Editar perfil não grava mais exploreOnly', () {
    final s = _src('lib/pages/edit_profile_page.dart');
    expect(s, contains('_dmBlockedField()'));
    expect(s.contains("'exploreOnly': _exploreOnly"), isFalse);
    expect(s.contains('_exploreOnlyField()'), isFalse);
    expect(s, contains('DmBlock.unlockAndNotify'));
  });

  testWidgets('2º cartão do pop-up escolhe bloquear DM', (tester) async {
    bool? got;
    await tester.pumpWidget(_app(Builder(builder: (ctx) {
      return TextButton(
        onPressed: () => WelcomeChoiceDialog.show(ctx, onChoose: (v) async {
          got = v;
        }),
        child: const Text('OPEN'),
      );
    })));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.text('Bloquear mensagens privadas'), findsWidgets);
    await tester.tap(find.byKey(const Key('welcome_explore_only')));
    await tester.pumpAndSettle();
    expect(got, isTrue);
  });

  testWidgets('barra de aviso desbloqueia pelo botão', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_app(Scaffold(
      bottomNavigationBar: DmBlockedSelfBar(onUnlock: () => tapped = true),
    )));
    expect(
        find.text(
            'Seu privado está bloqueado. Para conhecer pessoas, desbloqueie.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('dm_blocked_unlock')));
    expect(tapped, isTrue);
  });

  test('SnackBar de auto-bloqueio oferece desbloquear', () {
    final s = _src('lib/services/dm_block.dart');
    expect(s, contains('offerUnlock: true'));
    expect(s, contains('unlockAndNotify'));
    expect(s, contains('SnackBarAction'));
  });
}
