import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:socialchat_mvp/l10n/app_texts.dart';
import 'package:socialchat_mvp/pages/signup_photo_name_page.dart';
import 'package:socialchat_mvp/widgets/profile_photo_picker.dart';

Map<String, dynamic> _cityData({String name = '', String photoUrl = ''}) => {
      'homeCountryCode': 'br',
      'countryLocked': true,
      'country': 'Brasil',
      'cityName': 'Campo Mourão',
      'stateName': 'PR',
      'cityLat': -24.046,
      'cityLng': -52.378,
      if (name.isNotEmpty) 'name': name,
      if (photoUrl.isNotEmpty) 'photoUrl': photoUrl,
    };

Future<void> _fonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/Downloads/flutter'}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in [
    'Roboto-Regular',
    'Roboto-Medium',
    'Roboto-Bold',
    'Roboto-Black',
  ]) {
    final file = File('$dir/$f.ttf');
    if (file.existsSync()) {
      roboto.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
  }
  await roboto.load();
  final icons = File('$dir/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await l.load();
  }
}

void main() {
  setUpAll(() async {
    final raw = File('lib/l10n/pt-BR.json').readAsStringSync();
    AppTexts.loadFromMap(
      jsonDecode(raw) as Map<String, dynamic>,
      const Locale('pt', 'BR'),
    );
    await _fonts();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Map<String, dynamic>? initialData,
    String uid = 'u1',
    Future<void> Function(String, Map<String, dynamic>)? onSave,
    Future<void> Function()? onLogout,
    Future<String?> Function(String)? pickPhoto,
    String? providerPhotoUrl,
    bool wrapForGolden = false,
  }) async {
    final page = SignupPhotoNamePage(
      initialData: initialData ?? _cityData(),
      uid: uid,
      onSave: onSave,
      onLogout: onLogout,
      pickPhoto: pickPhoto,
      providerPhotoUrl: providerPhotoUrl,
    );
    final home = wrapForGolden
        ? RepaintBoundary(key: const Key('shot'), child: page)
        : page;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Roboto',
          colorScheme: const ColorScheme.light(
            primary: Color(0xFF313A5F),
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: Color(0xFF111827),
          ),
        ),
        home: home,
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('mostra título, foto, nome, Sair e Excluir em pt-BR', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('Seu nome e sua foto'), findsOneWidget);
    expect(
      find.text(
        'Assim as pessoas te reconhecem no Remdy. Nome e foto são obrigatórios.',
      ),
      findsOneWidget,
    );
    expect(find.byType(ProfilePhotoPicker), findsOneWidget);
    expect(
        find.text('Adicione sua foto de perfil (obrigatória)'), findsOneWidget);
    expect(find.byKey(const Key('signup_photo_name_field')), findsOneWidget);
    expect(find.text('Nome'), findsOneWidget);
    expect(find.text('Digite seu nome completo'), findsOneWidget);
    expect(find.text('Continuar'), findsOneWidget);
    expect(find.byKey(const Key('signup_photo_name_logout')), findsOneWidget);
    expect(find.byKey(const Key('signup_photo_name_delete')), findsOneWidget);
    expect(find.byKey(const Key('signup_photo_name_continue')), findsOneWidget);
  });

  testWidgets('sem nome ou foto não grava', (tester) async {
    Map<String, dynamic>? saved;
    await pumpPage(
      tester,
      onSave: (uid, payload) async {
        saved = payload;
      },
    );

    await tester.tap(find.byKey(const Key('signup_photo_name_continue')));
    await tester.pump();
    expect(saved, isNull);
    expect(find.text('Digite seu nome completo'), findsWidgets);

    await tester.enterText(
      find.byKey(const Key('signup_photo_name_field')),
      'Maria Silva',
    );
    await tester.tap(find.byKey(const Key('signup_photo_name_continue')));
    await tester.pump();
    expect(saved, isNull);
    expect(
      find.text('Adicione uma foto de perfil para continuar.'),
      findsWidgets,
    );
  });

  testWidgets('Sair dispara onLogout', (tester) async {
    var loggedOut = false;
    await pumpPage(
      tester,
      onLogout: () async {
        loggedOut = true;
      },
    );
    await tester.tap(find.byKey(const Key('signup_photo_name_logout')));
    await tester.pump();
    expect(loggedOut, isTrue);
  });

  test('payload de users e publicUsers só tem foto, nome e busca', () {
    final user = SignupPhotoNamePage.userPayload(
      photoUrl: 'https://example.com/p.jpg',
      name: '  Maria Silva  ',
      updatedAt: 'now',
    );
    expect(user.containsKey('profileComplete'), isFalse);
    expect(user.containsKey('interests'), isFalse);
    expect(user.containsKey('about'), isFalse);
    expect(user['name'], 'Maria Silva');
    expect(user['photoUrl'], 'https://example.com/p.jpg');
    expect(user['profilePhotoUrl'], 'https://example.com/p.jpg');
    expect(user['updatedAt'], 'now');

    final public = SignupPhotoNamePage.publicPayload(
      uid: 'u1',
      photoUrl: 'https://example.com/p.jpg',
      name: 'Maria Silva',
      existing: _cityData(),
      updatedAt: 'now',
    );
    expect(public.containsKey('profileComplete'), isFalse);
    expect(public.containsKey('interests'), isFalse);
    expect(public.containsKey('about'), isFalse);
    expect(public['uid'], 'u1');
    expect(public['name'], 'Maria Silva');
    expect(public['photoUrl'], 'https://example.com/p.jpg');
    expect(public['profilePhotoUrl'], 'https://example.com/p.jpg');
    expect(public['nameSearch'], isNotNull);
    expect(public['citySearch'], isNotNull);
  });

  test('a página nunca marca profileComplete nem grava interesses no código',
      () {
    final src =
        File('lib/pages/signup_photo_name_page.dart').readAsStringSync();
    expect(src, isNot(contains("'profileComplete'")));
    expect(src, isNot(contains('"profileComplete"')));
    expect(src, isNot(contains("'interests'")));
    expect(src, isNot(contains('"interests"')));
    expect(src, contains('ProfilePhotoPicker'));
    expect(src, contains('pickAndUpload'));
    expect(src, contains('PublicUserSearchFields.build'));
  });

  testWidgets('print pt-BR da tela nova de foto e nome', (tester) async {
    final view = tester.view;
    view.physicalSize = const Size(390 * 2, 844 * 2);
    view.devicePixelRatio = 2;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);

    await pumpPage(tester, wrapForGolden: true);
    await tester.pumpAndSettle();
    await expectLater(
      find.byKey(const Key('shot')),
      matchesGoldenFile('goldens/13_foto_cadastro.png'),
    );
  });
}
