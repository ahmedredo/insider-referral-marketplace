import 'package:flutter/widgets.dart';

import 'google_web_button_stub.dart' if (dart.library.js_interop) 'google_web_button_web.dart' as impl;

/// Google's own "Continue with Google" button. Browsers only: on the web Google signs people in through its button,
/// not through a picker the app opens; phones never show it.
Widget googleRenderedButton(String lang) => impl.googleRenderedButton(lang);
