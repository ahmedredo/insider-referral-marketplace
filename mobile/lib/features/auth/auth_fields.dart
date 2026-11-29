import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../common/forms.dart';

/// Settings shortcut for screens shown before sign-in (language switch).
class SettingsAction extends ConsumerWidget {
  const SettingsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
        tooltip: ref.watch(i18nProvider).t('m.settings.title'),
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => context.push(Paths.settings),
      );
}

/// Labelled text field. Emails, phones and links are always typed left-to-right.
class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.serverError,
    this.validator,
    this.keyboardType,
    this.autofillHints,
    this.ltr = false,
    this.obscure = false,
    this.suffix,
    this.inputFormatters,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint, helper, serverError;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final bool ltr, obscure;
  final Widget? suffix;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 16),
        child: TextFormField(
          controller: controller,
          validator: validator,
          keyboardType: keyboardType,
          autofillHints: autofillHints,
          obscureText: obscure,
          autocorrect: !(ltr || obscure),
          enableSuggestions: !(ltr || obscure),
          textDirection: ltr ? TextDirection.ltr : null,
          inputFormatters: inputFormatters,
          textInputAction: textInputAction,
          onFieldSubmitted: onSubmitted,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            hintTextDirection: ltr ? TextDirection.ltr : null,
            helperText: helper,
            helperMaxLines: 3,
            errorText: serverError,
            errorMaxLines: 3,
            suffixIcon: suffix,
          ),
        ),
      );
}

/// Phone input: Arabic digits become ASCII; digits and a leading + only.
class PhoneFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = normalizeDigits(newValue.text);
    final plus = raw.startsWith('+') ? '+' : '';
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 13) digits = digits.substring(0, 13);
    final text = '$plus$digits';
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
