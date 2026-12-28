import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as gsi;

Widget googleRenderedButton(String lang) => gsi.renderButton(
  configuration: gsi.GSIButtonConfiguration(
    text: gsi.GSIButtonText.continueWith,
    size: gsi.GSIButtonSize.large,
    shape: gsi.GSIButtonShape.rectangular,
    minimumWidth: 300,
    // the app's language (Google would follow the signed-in Google account's language)
    locale: lang,
  ),
);
