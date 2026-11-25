import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:socialchat_mvp/l10n/app_texts.dart';
import 'package:socialchat_mvp/pages/signup_city_page.dart';
import 'package:socialchat_mvp/services/device_location_service.dart';
import 'package:socialchat_mvp/widget/city_search_dialog.dart';

void main() {
  setUpAll(() {
    final raw = File('lib/l10n/pt-BR.json').readAsStringSync();
    AppTexts.loadFromMap(
      jsonDecode(raw) as Map<String, dynamic>,
      const Locale('pt', 'BR'),
    );
  });

  testWidgets('mostra país, cidade, GPS e não grava profileComplete', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: SignupCityPage(
          initialData: const {'homeCountryCode': 'br', 'countryLocked': true},
          uid: 'u1',
          onSave: (uid, payload) async {
            saved = payload;
          },
          openCitySearch: (country) async => CitySearchResult(
            cityName: 'Curitiba',
            stateName: 'Paraná',
            displayLocation: 'Curitiba, Paraná, Brasil',
            placeId: 'x',
            lat: -25.4284,
            lng: -49.2733,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Escolha sua cidade'), findsOneWidget);
    expect(
      find.text(
        'Assim a gente te mostra pessoas, grupos e eventos da sua cidade.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('signup_city_country')), findsOneWidget);
    expect(find.byKey(const Key('signup_city_gps')), findsOneWidget);
    expect(find.byKey(const Key('signup_city_logout')), findsOneWidget);
    expect(find.byKey(const Key('signup_city_delete')), findsOneWidget);
    expect(find.text('Usar minha localização'), findsOneWidget);

    await tester.tap(find.byKey(const Key('signup_city_city')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Curitiba, Paraná, Brasil'), findsOneWidget);

    await tester.tap(find.byKey(const Key('signup_city_continue')));
    await tester.pump();
    await tester.pump();
    expect(saved, isNotNull);
    expect(saved!.containsKey('profileComplete'), isFalse);
    expect(saved!['cityName'], 'Curitiba');
    expect(saved!['cityLat'], -25.4284);
    expect(saved!['countryLocked'], isTrue);
    expect(saved!['homeCountryCode'], isNotNull);
  });

  testWidgets('GPS fora de BR/CA avisa e não trava o país', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SignupCityPage(
          initialData: const {},
          uid: 'u1',
          onSave: (uid, payload) async {},
          useLocation: () async => const DeviceLocationFix(
            latitude: 48.85,
            longitude: 2.35,
            countryCode: 'fr',
            cityName: 'Paris',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('signup_city_gps')));
    await tester.pump();
    await tester.pump();
    expect(
      find.textContaining('aberto só no Brasil e no Canadá'),
      findsOneWidget,
    );
  });

  test('a página de cidade nunca marca profileComplete no código', () {
    final src = File('lib/pages/signup_city_page.dart').readAsStringSync();
    expect(src, isNot(contains("'profileComplete'")));
    expect(src, isNot(contains('"profileComplete"')));
  });
}
