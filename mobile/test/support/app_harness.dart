import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/app.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/auth/token_store.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

Map<String, String> _read(String f) =>
    (jsonDecode(File('assets/i18n/$f').readAsStringSync()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

final testDicts = Dictionaries(ar: _read('ar.json'), en: _read('en.json'));
final en = I18n(Lang.en, testDicts);
final ar = I18n(Lang.ar, testDicts);

/// The whole app with the real session + Dio stack, talking to [adapter] instead of a server.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  required FakeAdapter adapter,
  MemoryTokenStore? store,
  Lang lang = Lang.en,
  bool onboardingSeen = true,
  Map<String, Object> prefs = const {},
  bool settle = true,
  List<Override> overrides = const [],
}) async {
  // a tall phone-width screen, so whole pages and sheets are built without scrolling
  tester.view
    ..physicalSize = const Size(412, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'lang': lang.name, 'onboardingSeen': onboardingSeen, ...prefs});
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      ...overrides,
      sharedPrefsProvider.overrideWithValue(sp),
      dictionariesProvider.overrideWithValue(testDicts),
      useGoogleFontsProvider.overrideWithValue(false),
      httpAdapterProvider.overrideWithValue(adapter),
      tokenStoreProvider.overrideWithValue(store ?? MemoryTokenStore()),
    ],
  );
  addTearDown(c.dispose);
  await c.read(sessionProvider.notifier).restore();
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const App()));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
  return c;
}

/// A store that restores into a signed-in user.
MemoryTokenStore signedInStore({String role = 'CANDIDATE', bool phoneVerified = true}) => MemoryTokenStore()
  ..refreshToken = 'r1'
  ..user = meFrom(role: role, phoneVerified: phoneVerified);

/// The text field labelled [label].
Finder field(String label) => find.ancestor(of: find.text(label), matching: find.byType(TextField));
