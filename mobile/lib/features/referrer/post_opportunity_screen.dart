import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/brand.dart';
import '../common/simple.dart';
import '../common/sheets.dart';
import '../common/taxonomy_pickers.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';
import 'commission_hold_banner.dart';
import 'offer_fields.dart';
import '../common/wide_layout.dart';
import 'referrer_providers.dart';

/// The existing opportunity's id from an OPPORTUNITY_EXISTS error. The API only puts it in the message
/// ("… id=42"), like the web app reads it; see README "API gaps".
int? existingOpportunityId(Object error) {
  final e = ApiError.of(error);
  if (e.code != 'OPPORTUNITY_EXISTS') return null;
  final m = RegExp(r'id=(\d+)').firstMatch(e.message ?? '');
  return m == null ? null : int.parse(m[1]!);
}

class PostOpportunityScreen extends ConsumerStatefulWidget {
  const PostOpportunityScreen({super.key});

  @override
  ConsumerState<PostOpportunityScreen> createState() => _PostOpportunityScreenState();
}

class _PostOpportunityScreenState extends ConsumerState<PostOpportunityScreen> {
  final _form = GlobalKey<FormState>();

  /// Back to the top after a server error, where its banner is ("already posted — join it").
  final _scroll = ScrollController();
  final _title = TextEditingController();
  final _link = TextEditingController();
  String? _location;
  final _description = TextEditingController();
  final _price = TextEditingController(text: '200');
  final _capacity = TextEditingController(text: '10');

  /// Profession: one specialization (required), the employer's industry (the company's when left empty), skills.
  Profession _profession = Profession.any;
  bool _professionMissing = false;
  String? _industry;
  List<String> _skills = const [];
  CapacityMode _mode = CapacityMode.total;
  String? _level;
  bool _internal = false;
  EmploymentType? _employment;
  WorkMode? _workMode;
  DateTime? _deadline;
  bool _busy = false;

  /// The optional details are open.
  bool _more = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _prefillIndustry();
  }

  /// The company's usual industry (set by our team or by earlier posts), like the website; only while none is picked.
  Future<void> _prefillIndustry() async {
    try {
      final p = await ref.read(referrerProfileProvider.future);
      if (p.companyId == null) return;
      final c = await ref.read(apiProvider).getCompany(p.companyId!);
      if (mounted && _industry == null && c.industry != null) setState(() => _industry = c.industry!.code);
    } catch (_) {
      // optional: the referrer picks it themselves
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _link, _description, _price, _capacity]) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  String? _blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _submit() async {
    final formOk = _form.currentState!.validate();
    setState(() => _professionMissing = _profession.specialization == null);
    if (_busy || !formOk || _professionMissing) return;
    final t = ref.read(i18nProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final o = await ref
          .read(apiProvider)
          .createOpportunity(
            CreateOpportunity(
              title: _title.text.trim(),
              jobLink: _internal ? null : _blank(_link), // internal roles have no job link (field hidden)
              internal: _internal,
              specialization: _profession.specialization!,
              industry: _industry,
              skills: _skills,
              capacityMode: _mode,
              seniority: _level,
              employmentType: _employment,
              workMode: _workMode,
              applicationDeadline: _deadline,
              location: _location,
              description: _blank(_description),
              price: int.tryParse(_price.text),
              capacity: int.parse(_capacity.text),
            ),
          );
      hapticSuccess();
      ref
        ..invalidate(myOffersProvider)
        ..invalidate(opportunityFeedProvider);
      _location = null;
      for (final c in [_title, _link, _description]) {
        c.clear();
      }
      setState(() {
        _deadline = null;
        _skills = const [];
      });
      if (!mounted) return;
      showToast(context, t.t('post.created'));
      context.push(Paths.opportunity(o.id));
    } catch (e) {
      if (isPostingHoldError(ApiError.of(e).code)) {
        ref
          ..invalidate(commissionsProvider)
          ..invalidate(referrerProfileProvider);
      }
      if (!mounted) return;
      setState(() => _error = e);
      if (_scroll.hasClients) unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final profile = ref.watch(referrerProfileProvider).valueOrNull;
    final existing = _error == null ? null : existingOpportunityId(_error!);
    final tx = ref.watch(taxonomyProvider).valueOrNull;
    final hold = ref.watch(postingHoldProvider);

    // on a laptop (web app) two short fields share a row
    Widget pair(Widget a, Widget b) => cardColumns(context) > 1
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, b]);
    Widget picker(String label, String? value, VoidCallback onTap) =>
        NavRow(inset: 0, title: label, value: value, picked: value != null, onTap: onTap);
    final more = _more || fieldError(_error, 'skills', t) != null;

    return StickyActionScaffold(
      appBar: AppBar(),
      body: Form(
        key: _form,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
          children: [
            PageHead(t.t('m.posts.post'), subtitle: profile?.companyName, padding: EdgeInsets.zero),
            const SizedBox(height: 28),
            // posting is on hold: only what to do first (what was typed stays, and shows again after)
            if (hold != null)
              PostingHoldBanner(hold: hold)
            else ...[
              if (existing != null) ...[
                NoticeBanner(t.t('post.exists'), tone: Tone.info),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => context.push(Paths.opportunity(existing)),
                  icon: const Icon(Icons.group_add_outlined),
                  label: Text(t.t('m.post.joinInstead')),
                ),
                const SizedBox(height: 16),
              ] else if (_error != null) ...[
                NoticeBanner(t.error(_error!)),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _title,
                decoration: InputDecoration(labelText: t.t('post.jobTitle')),
                validator: (v) => (v ?? '').trim().isEmpty ? t.t('m.val.required') : null,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _internal,
                onChanged: (v) => setState(() => _internal = v),
                title: Text(t.t('post.internal')),
              ),
              // a public role needs its job link; internal roles don't have one, so the field is hidden for them
              if (!_internal) ...[
                const SizedBox(height: 8),
                TextFormField(
                  controller: _link,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: t.t('post.jobLink'),
                    hintText: 'https://',
                    helperText: t.t('post.dedupHint'),
                    helperMaxLines: 2,
                    errorText: fieldError(_error, 'jobLink', t),
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.isEmpty) return t.t('m.val.required');
                    return RegExp(r'^https?://\S+$').hasMatch(s) ? null : t.t('m.val.url');
                  },
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 20),
              ],
              InkWell(
                onTap: () async {
                  final v = await pickProfession(context, ref, allowField: false, selected: _profession);
                  if (v != null) {
                    setState(() {
                      _profession = v;
                      _professionMissing = false;
                    });
                  }
                },
                borderRadius: AppRadius.sm,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: t.t('tx.profession'),
                    errorText: _professionMissing ? t.t('tx.professionRequired') : null,
                    suffixIcon: const Icon(Icons.arrow_drop_down),
                  ),
                  child: Text(
                    _profession.specialization == null
                        ? t.t('tx.professionPlaceholder')
                        : [?tx?.fieldOf(_profession.specialization)?.name, ?professionLabel(tx, _profession, t)].join(' › '),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              PriceCapacityFields(price: _price, capacity: _capacity, mode: _mode, onMode: (m) => setState(() => _mode = m)),
              const SizedBox(height: 16),
              RevealLink(label: t.t(more ? 'm.post.less' : 'm.post.more'), open: more, onTap: () => setState(() => _more = !_more)),
              Reveal(
                open: more,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    picker(t.t('tx.industry'), _industry == null ? null : (tx?.industryName(_industry) ?? _industry!), () async {
                      final v = await pickIndustry(context, ref, selected: _industry, anyLabel: t.t('tx.chooseIndustry'));
                      if (v != null) setState(() => _industry = v.isEmpty ? null : v);
                    }),
                    const SizedBox(height: 12),
                    SkillsInput(
                      skills: _skills,
                      specialization: _profession.specialization,
                      errorText: fieldError(_error, 'skills', t),
                      onChanged: (v) => setState(() => _skills = v),
                    ),
                    const SizedBox(height: 12),
                    pair(
                      picker(t.t('post.seniority'), _level == null ? null : t.t('seniority.$_level'), () async {
                        final v = await showChoiceSheet<String>(
                          context,
                          title: t.t('post.seniority'),
                          options: [for (final s in seniorities) (s, t.t('seniority.$s'))],
                          selected: _level,
                          anyLabel: '—',
                          clearValue: '',
                        );
                        if (v != null) setState(() => _level = v.isEmpty ? null : v);
                      }),
                      picker(t.t('post.employmentType'), _employment == null ? null : t.t('employment.${_employment!.wire}'), () async {
                        final v = await showChoiceSheet<EmploymentType?>(
                          context,
                          title: t.t('post.employmentType'),
                          options: [for (final e in EmploymentType.values) (e, t.t('employment.${e.wire}'))],
                          selected: _employment,
                        );
                        if (v != null) setState(() => _employment = v);
                      }),
                    ),
                    pair(
                      picker(t.t('post.workMode'), _workMode == null ? null : t.t('workMode.${_workMode!.wire}'), () async {
                        final v = await showChoiceSheet<WorkMode?>(
                          context,
                          title: t.t('post.workMode'),
                          options: [for (final m in WorkMode.values) (m, t.t('workMode.${m.wire}'))],
                          selected: _workMode,
                        );
                        if (v != null) setState(() => _workMode = v);
                      }),
                      Row(
                        children: [
                          Expanded(
                            child: picker(t.t('post.deadline'), _deadline == null ? null : t.date(_deadline, withTime: false), () async {
                              final today = DateTime.now();
                              final d = await showDatePicker(
                                context: context,
                                firstDate: DateTime(today.year, today.month, today.day),
                                lastDate: today.add(const Duration(days: 365)),
                                initialDate: _deadline ?? today.add(const Duration(days: 14)),
                                helpText: t.t('m.post.pickDeadline'),
                              );
                              if (d != null) setState(() => _deadline = d);
                            }),
                          ),
                          if (_deadline != null)
                            IconButton(
                              tooltip: t.t('m.post.noDeadline'),
                              icon: Icon(Icons.close_rounded, color: context.colors.muted),
                              onPressed: () => setState(() => _deadline = null),
                            ),
                        ],
                      ),
                    ),
                    // the same list as the jobs filter, so the job is found under its city
                    picker(t.t('opp.location'), _location == null ? null : t.city(_location!), () async {
                      final v = await pickCity(context, selected: _location, anyLabel: '—');
                      if (v != null) setState(() => _location = v.isEmpty ? null : v);
                    }),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _description,
                      minLines: 3,
                      maxLines: 8,
                      decoration: InputDecoration(labelText: t.t('post.description'), alignLabelWithHint: true),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      bottom: hold != null ? null : BusyButton(label: t.t('m.post.submit'), busy: _busy, onPressed: _submit),
    );
  }
}
