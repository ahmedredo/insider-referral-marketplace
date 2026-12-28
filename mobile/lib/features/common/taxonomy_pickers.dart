import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'sheets.dart';
import 'widgets.dart';

/// The categories as the server names them (English).
final _serverTaxonomyProvider = FutureProvider<Taxonomy>((ref) => ref.watch(apiProvider).taxonomy());

/// Job categories for every profession, named in the app's language (cached on the server for 10 minutes; kept while
/// the app runs).
final taxonomyProvider = FutureProvider<Taxonomy>((ref) async {
  final t = ref.watch(i18nProvider);
  return _translate(await ref.watch(_serverTaxonomyProvider.future), t);
});

/// Loads the categories again after a failure.
void reloadTaxonomy(WidgetRef ref) => ref.invalidate(_serverTaxonomyProvider);

Taxonomy _translate(Taxonomy tx, I18n t) {
  if (!t.isAr) return tx;
  return Taxonomy(
    fields: [
      for (final f in tx.fields)
        JobField(
          code: f.code,
          name: t.category('field', f.code, f.name),
          serverName: f.name,
          specializations: [for (final s in f.specializations) Label(s.code, t.category('spec', s.code, s.name), s.name)],
        ),
    ],
    industries: [for (final i in tx.industries) Label(i.code, t.category('industry', i.code, i.name), i.name)],
    seniorities: tx.seniorities,
  );
}

/// A whole field ("All of Engineering") or one specialization. Both null = any profession.
class Profession {
  const Profession({this.field, this.specialization});

  static const any = Profession();

  final String? field, specialization;

  bool get isAny => field == null && specialization == null;

  @override
  bool operator ==(Object other) => other is Profession && other.field == field && other.specialization == specialization;

  @override
  int get hashCode => Object.hash(field, specialization);
}

/// "Civil Engineering", "All of Engineering", or null for any.
String? professionLabel(Taxonomy? tx, Profession p, I18n t) {
  if (p.specialization != null) return tx?.specializationName(p.specialization) ?? p.specialization;
  if (p.field != null) return t.t('tx.allOf', {'field': tx?.field(p.field)?.name ?? p.field});
  return null;
}

/// Lower case without extra spaces, for matching typed text against names. Arabic letters people type
/// interchangeably (أ إ آ ا, ة ه, ى ي) count as the same, and vowel marks are ignored.
String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The typed text [q] is in the shown name or in the server's English one.
bool _matches(String q, String name, String? serverName) => _norm(name).contains(q) || (serverName != null && _norm(serverName).contains(q));

/// Searchable list of professions grouped by field. [allowField]: a whole field can be picked (filters, alerts);
/// [anyLabel]: an "any profession" row (returns [Profession.any]). Null when dismissed.
Future<Profession?> pickProfession(
  BuildContext context,
  WidgetRef ref, {
  bool allowField = true,
  String? anyLabel,
  Profession? selected,
}) async {
  final t = ref.read(i18nProvider);
  final Taxonomy tx;
  try {
    tx = await ref.read(taxonomyProvider.future);
  } catch (e) {
    if (context.mounted) showToast(context, t.error(e), error: true);
    return null;
  }
  if (!context.mounted) return null;
  return showModalBottomSheet<Profession>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _ProfessionSheet(tx: tx, allowField: allowField, anyLabel: anyLabel, selected: selected),
  );
}

class _ProfessionSheet extends ConsumerStatefulWidget {
  const _ProfessionSheet({required this.tx, required this.allowField, this.anyLabel, this.selected});

  final Taxonomy tx;
  final bool allowField;
  final String? anyLabel;
  final Profession? selected;

  @override
  ConsumerState<_ProfessionSheet> createState() => _ProfessionSheetState();
}

class _ProfessionSheetState extends ConsumerState<_ProfessionSheet> {
  String _q = '';

  /// Fields shown open. Every field starts closed (only its name), except the one holding the current choice;
  /// while searching, every field with a match is open.
  late final Set<String> _open = {if (widget.selected?.field != null) widget.selected!.field!};

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final q = _norm(_q);
    final rows = <Widget>[];
    Widget tile(String label, Profession value, {String? sub, bool header = false}) {
      final on = widget.selected == value;
      return ListTile(
        dense: !header,
        contentPadding: EdgeInsetsDirectional.only(start: header ? 24 : 40, end: 24),
        title: Text(label, style: header ? theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700) : null),
        subtitle: sub == null ? null : Text(sub),
        selected: on,
        trailing: on ? const Icon(Icons.check) : null,
        onTap: () => Navigator.pop(context, value),
      );
    }

    if (widget.anyLabel != null && q.isEmpty) rows.add(tile(widget.anyLabel!, Profession.any, header: true));
    for (final f in widget.tx.fields) {
      final fieldHit = q.isEmpty || _matches(q, f.name, f.serverName);
      final specs = [
        for (final s in f.specializations)
          if (fieldHit || _matches(q, s.name, s.serverName)) s,
      ];
      if (!fieldHit && specs.isEmpty) continue;
      final open = q.isNotEmpty || _open.contains(f.code);
      // the field's name: tap to open or close its specializations
      rows.add(
        ListTile(
          key: ValueKey('field-${f.code}'),
          contentPadding: const EdgeInsetsDirectional.only(start: 24, end: 16),
          title: Text(f.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          trailing: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
          onTap: q.isNotEmpty ? null : () => setState(() => _open.contains(f.code) ? _open.remove(f.code) : _open.add(f.code)),
        ),
      );
      if (!open) continue;
      if (widget.allowField && fieldHit) rows.add(tile(t.t('tx.allOf', {'field': f.name}), Profession(field: f.code)));
      for (final s in specs) {
        rows.add(
          tile(
            s.name,
            Profession(field: f.code, specialization: s.code),
            sub: q.isNotEmpty && !fieldHit ? f.name : null,
          ),
        );
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .8,
      maxChildSize: .95,
      builder: (_, scroll) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
              child: Text(t.t('tx.profession'), style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
              child: TextField(
                autofocus: false,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.t('tx.professionPlaceholder')),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Padding(padding: const EdgeInsetsDirectional.all(24), child: Text(t.t('tx.noMatch')))
                  : ListView(controller: scroll, children: rows),
            ),
          ],
        ),
      ),
    );
  }
}

/// Industry from the taxonomy; [anyLabel] adds "any industry" (returns ''). Null when dismissed.
Future<String?> pickIndustry(BuildContext context, WidgetRef ref, {String? selected, String? anyLabel}) async {
  final t = ref.read(i18nProvider);
  final Taxonomy tx;
  try {
    tx = await ref.read(taxonomyProvider.future);
  } catch (e) {
    if (context.mounted) showToast(context, t.error(e), error: true);
    return null;
  }
  if (!context.mounted) return null;
  return showChoiceSheet<String>(
    context,
    title: t.t('tx.industry'),
    options: [for (final i in tx.industries) (i.code, i.name)],
    selected: selected,
    anyLabel: anyLabel,
    clearValue: '',
  );
}

/// Egypt's cities, the biggest first, with a search box (Arabic or English). Returns the English name, '' for
/// [anyLabel], or null when dismissed. A place that isn't listed (another country, a district) can be used as typed.
Future<String?> pickCity(BuildContext context, {String? selected, String? anyLabel}) => showModalBottomSheet<String>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => _CitySheet(selected: (selected ?? '').isEmpty ? null : selected, anyLabel: anyLabel),
);

class _CitySheet extends ConsumerStatefulWidget {
  const _CitySheet({this.selected, this.anyLabel});

  final String? selected, anyLabel;

  @override
  ConsumerState<_CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends ConsumerState<_CitySheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final q = _norm(_q);
    final typed = _q.trim();
    final selected = widget.selected?.toLowerCase();
    final hits = [
      for (final c in t.cities)
        if (q.isEmpty || _matches(q, c.label, c.name)) c,
    ];

    Widget tile(String label, String value) {
      final on = value.toLowerCase() == (selected ?? '');
      return ListTile(
        title: Text(label),
        selected: on,
        trailing: on ? const Icon(Icons.check) : null,
        onTap: () => Navigator.pop(context, value),
      );
    }

    Widget header(String key) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
      child: Semantics(
        header: true,
        child: Text(t.t(key), style: theme.textTheme.labelLarge?.copyWith(color: context.colors.muted)),
      ),
    );

    final listed = selected == null || t.cities.any((c) => c.name.toLowerCase() == selected);
    final rows = <Widget>[
      if (q.isEmpty) ...[
        if (widget.anyLabel != null) tile(widget.anyLabel!, ''),
        if (!listed) tile(widget.selected!, widget.selected!),
        header('opp.mainCities'),
        for (final c in hits.take(I18n.mainCities)) tile(c.label, c.name),
        header('opp.otherCities'),
        for (final c in hits.skip(I18n.mainCities)) tile(c.label, c.name),
      ] else ...[
        for (final c in hits) tile(c.label, c.name),
        if (!hits.any((c) => _norm(c.label) == q || _norm(c.name) == q))
          ListTile(
            leading: const Icon(Icons.edit_location_alt_outlined),
            title: Text(t.t('m.opp.useTyped', {'text': typed})),
            onTap: () => Navigator.pop(context, typed),
          ),
      ],
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .8,
        maxChildSize: .95,
        builder: (_, scroll) => SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
                child: Text(t.t('opp.location'), style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _q = v),
                  maxLength: 128,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.t('m.opp.searchCity'), counterText: ''),
                ),
              ),
              Expanded(
                child: ListView.builder(controller: scroll, itemCount: rows.length, itemBuilder: (_, i) => rows[i]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Skills for a job post (up to 15): suggestions while typing (any spelling), typical ones for the profession, and
/// a check before adding one that isn't listed (another spelling, "did you mean", or a job title). Like the website.
class SkillsInput extends ConsumerStatefulWidget {
  const SkillsInput({super.key, required this.skills, required this.onChanged, this.specialization, this.errorText});

  final List<String> skills;
  final ValueChanged<List<String>> onChanged;

  /// The profession picked for the job: its typical skills are offered.
  final String? specialization;
  final String? errorText;

  static const max = 15;

  @override
  ConsumerState<SkillsInput> createState() => _SkillsInputState();
}

class _SkillsInputState extends ConsumerState<SkillsInput> {
  final _text = TextEditingController();
  Timer? _debounce;
  List<SkillSuggestion> _suggestions = const [];
  List<SkillSuggestion> _typical = const [];
  SkillCheck? _check;
  String? _checked;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _loadTypical();
  }

  @override
  void didUpdateWidget(SkillsInput old) {
    super.didUpdateWidget(old);
    if (old.specialization != widget.specialization) _loadTypical();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadTypical() async {
    final spec = widget.specialization;
    if (spec == null) {
      setState(() => _typical = const []);
      return;
    }
    try {
      final s = await ref.read(apiProvider).suggestSkills(specialization: spec);
      if (mounted && spec == widget.specialization) setState(() => _typical = s);
    } catch (_) {}
  }

  bool _has(String name) => widget.skills.any((s) => s.toLowerCase() == name.toLowerCase());

  void _typed(String v) {
    setState(() {
      _check = null;
      _checked = null;
    });
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final id = ++_seq;
      try {
        final s = await ref.read(apiProvider).suggestSkills(q: q, specialization: widget.specialization);
        if (mounted && id == _seq) setState(() => _suggestions = s);
      } catch (_) {}
    });
  }

  void _add(String name) {
    final n = name.trim();
    if (n.isEmpty || _has(n) || widget.skills.length >= SkillsInput.max) return;
    widget.onChanged([...widget.skills, n]);
    _text.clear();
    setState(() {
      _suggestions = const [];
      _check = null;
      _checked = null;
    });
  }

  /// Enter / "add": a listed skill (any spelling) is added under its name; anything else is checked first.
  Future<void> _submit() async {
    final typed = _text.text.trim();
    if (typed.isEmpty) return;
    final exact = _suggestions.where(
      (s) => s.name.toLowerCase() == typed.toLowerCase() || s.matchedAlias?.toLowerCase() == typed.toLowerCase(),
    );
    if (exact.isNotEmpty) return _add(exact.first.name);
    if (_checked == typed) return _add(typed); // already warned: add as typed
    try {
      final c = await ref.read(apiProvider).checkSkill(typed);
      if (!mounted) return;
      if (c.match != null) return _add(c.match!.name);
      if (c.didYouMean.isEmpty && !c.looksLikeTitle) return _add(typed);
      setState(() {
        _check = c;
        _checked = typed;
      });
    } catch (_) {
      _add(typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final full = widget.skills.length >= SkillsInput.max;
    final typical = [
      for (final s in _typical)
        if (!_has(s.name)) s,
    ].take(10).toList();
    final typed = _text.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.skills.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in widget.skills)
                InputChip(
                  label: Text(s),
                  onDeleted: () => widget.onChanged([
                    for (final x in widget.skills)
                      if (x != s) x,
                  ]),
                ),
            ],
          ),
        if (!full) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            onChanged: _typed,
            onSubmitted: (_) => _submit(),
            textInputAction: TextInputAction.done,
            maxLength: 40,
            decoration: InputDecoration(
              labelText: '${t.t('post.requirements')} (${t.t('common.optional')})',
              hintText: widget.skills.isEmpty ? t.t('tx.skillsPlaceholder') : t.t('tx.addSkill'),
              helperText: t.t('post.requirementsHint'),
              helperMaxLines: 3,
              errorText: widget.errorText,
              counterText: '',
              suffixIcon: typed.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.add_rounded), tooltip: t.t('candidate.addInterest'), onPressed: _submit),
            ),
          ),
        ],
        if (_check case final c?) ...[
          const SizedBox(height: 6),
          if (c.looksLikeTitle) NoticeBanner(t.t('skills.looksLikeTitle', {'text': typed}), tone: Tone.warn),
          if (c.didYouMean.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(t.t('skills.didYouMean'), style: theme.textTheme.bodySmall),
                for (final s in c.didYouMean) ActionChip(label: Text(s.name), onPressed: () => _add(s.name)),
                if (c.titleHint != null) ActionChip(label: Text(c.titleHint!.name), onPressed: () => _add(c.titleHint!.name)),
              ],
            ),
          if (!c.looksLikeTitle)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: () => _add(typed), child: Text(t.t('skills.addAsNew', {'text': typed}))),
            ),
        ] else if (_suggestions.isNotEmpty && typed.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final s in _suggestions.where((s) => !_has(s.name)).take(8))
                ActionChip(label: Text(s.matchedAlias == null ? s.name : '${s.name} (${s.matchedAlias})'), onPressed: () => _add(s.name)),
            ],
          ),
        if (typical.isNotEmpty && !full && typed.isEmpty) ...[
          const SizedBox(height: 6),
          Text(t.t('skills.typical'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final s in typical)
                ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(s.name), onPressed: () => _add(s.name)),
            ],
          ),
        ],
      ],
    );
  }
}
