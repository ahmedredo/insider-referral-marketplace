import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'widgets.dart';

/// What was picked: an existing company (with [id]), or a new name to add.
class CompanyChoice {
  const CompanyChoice({this.id, required this.name, this.approved = true});

  final int? id;
  final String name;
  final bool approved;

  bool get isNew => id == null;
}

/// Lower-cased, single-spaced: the same comparison the server uses ("Nokia" = "nokia" = " NOKIA ").
String companyKey(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Type a company name: matching companies appear (ignoring case); pick one, or add a new one if it isn't there.
/// New companies are checked by our team. Same behaviour as the website's company picker.
class CompanyPicker extends ConsumerStatefulWidget {
  const CompanyPicker({super.key, required this.onChanged, this.initial, this.errorText});

  /// Called with the choice, or null while the text doesn't match a choice.
  final ValueChanged<CompanyChoice?> onChanged;

  /// Starting text, e.g. the current company.
  final String? initial;
  final String? errorText;

  @override
  ConsumerState<CompanyPicker> createState() => _CompanyPickerState();
}

class _CompanyPickerState extends ConsumerState<CompanyPicker> {
  late final _text = TextEditingController(text: widget.initial ?? '');
  final _focus = FocusNode();
  Timer? _debounce;
  List<Company> _results = const [];
  CompanyChoice? _value;
  int _searchId = 0;

  @override
  void initState() {
    super.initState();
    // a name given up front: if it's a company we already have, use it, so it isn't shown as "new"
    final start = widget.initial?.trim() ?? '';
    if (start.isNotEmpty) _search(start, pickExact: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _cleaned => _text.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Offer "add" only when nothing with this exact name (ignoring case) exists.
  bool get _showAdd => _cleaned.length >= 2 && !_results.any((c) => companyKey(c.name) == companyKey(_cleaned));

  void _typed(String v) {
    if (_value != null && companyKey(_value!.name) != companyKey(v)) _set(null);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(v));
  }

  Future<void> _search(String q, {bool pickExact = false}) async {
    final id = ++_searchId;
    final query = q.trim();
    if (query.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    try {
      final found = await ref.read(apiProvider).searchCompanies(q: query);
      if (!mounted || id != _searchId) return;
      setState(() => _results = found);
      if (pickExact) {
        final exact = found.where((c) => companyKey(c.name) == companyKey(query)).firstOrNull;
        _set(exact == null ? CompanyChoice(name: query) : CompanyChoice(id: exact.id, name: exact.name, approved: exact.approved));
      }
    } catch (_) {
      // offline: the person can still add the name as new
    }
  }

  void _set(CompanyChoice? c) {
    setState(() => _value = c);
    widget.onChanged(c);
  }

  void _pick(CompanyChoice c) {
    _text.text = c.name;
    _text.selection = TextSelection.collapsed(offset: c.name.length);
    _focus.unfocus();
    setState(() => _results = const []);
    _set(c);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final colors = context.colors;
    final open = _focus.hasFocus && _value == null && (_results.isNotEmpty || _showAdd);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _text,
          focusNode: _focus,
          maxLength: 120,
          onChanged: _typed,
          onTap: () => setState(() {}),
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: t.t('verify.company'),
            hintText: t.t('company.placeholder'),
            counterText: '',
            errorText: widget.errorText,
          ),
        ),
        if (open)
          Card(
            margin: const EdgeInsetsDirectional.only(top: 4),
            child: Column(
              children: [
                for (final c in _results.take(8))
                  ListTile(
                    dense: true,
                    title: Text(c.name),
                    trailing: c.approved ? null : ToneChip(t.t('company.awaiting'), Tone.warn),
                    onTap: () => _pick(CompanyChoice(id: c.id, name: c.name, approved: c.approved)),
                  ),
                if (_showAdd)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.add_rounded, color: colors.brand),
                    title: Text(
                      t.t('company.add', {'name': _cleaned}),
                      style: TextStyle(color: colors.brand, fontWeight: FontWeight.w600),
                    ),
                    onTap: () => _pick(CompanyChoice(name: _cleaned)),
                  ),
              ],
            ),
          ),
        if (_value case final v?) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ToneChip(v.isNew ? '+ ${v.name}' : '✓ ${v.name}', v.isNew ? Tone.warn : Tone.good),
              if (v.isNew) Text(t.t('company.newHint'), style: Theme.of(context).textTheme.bodySmall),
              if (!v.isNew && !v.approved) Text(t.t('company.awaitingHint'), style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
        const SizedBox(height: 4),
        Text(t.t('company.hint'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
