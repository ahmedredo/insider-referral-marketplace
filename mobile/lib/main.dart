import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/auth/session.dart';
import 'core/i18n/i18n.dart';
import 'core/preferences.dart';
import 'core/push.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  final prefs = await SharedPreferences.getInstance();
  final dicts = await Dictionaries.load(rootBundle);

  final container = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs), dictionariesProvider.overrideWithValue(dicts)],
  );
  // reads the stored session; the splash screen shows until it's done
  unawaited(container.read(sessionProvider.notifier).restore());

  runApp(UncontrolledProviderScope(container: container, child: const App()));
  // after runApp: a tapped notification that opened the app goes through the router
  unawaited(PushNotifications(container).start());
}
