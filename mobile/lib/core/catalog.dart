import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show Bidi;

import 'i18n/i18n.dart';

/// Same lists as web/src/app/shared/shared.ts.
const roleCategories = [
  'SOFTWARE_ENGINEER', 'BACKEND', 'FRONTEND', 'MOBILE', 'DATA', 'DEVOPS', 'QA', //
  'PRODUCT', 'DESIGN', 'MARKETING', 'SALES', 'FINANCE', 'HR', 'OTHER',
];
const seniorities = ['INTERN', 'JUNIOR', 'MID', 'SENIOR', 'LEAD'];

/// Text someone typed keeps its own direction (an English message inside the Arabic UI reads LTR).
TextDirection textDirOf(String text) => Bidi.detectRtlDirectionality(text) ? TextDirection.rtl : TextDirection.ltr;

/// "Usually responds in 3 h".
String responseTime(int minutes, I18n t) {
  if (minutes < 60) return t.t('m.dur.minutes', {'n': t.number(minutes)});
  if (minutes < 1440) return t.t('m.dur.hours', {'n': t.number((minutes / 60).round())});
  return t.t('m.dur.days', {'n': t.number((minutes / 1440).round())});
}
