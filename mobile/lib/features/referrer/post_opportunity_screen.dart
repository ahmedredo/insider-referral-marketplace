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
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';
import 'offer_fields.dart';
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
  final _title = TextEditingController();
  final _link = TextEditingController();
  final _jobId = TextEditingController();
  final _location = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController(text: '200');
  final _capacity = TextEditingController(text: '10');
  String _role = 'SOFTWARE_ENGINEER';
  String? _level;
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    for (final c in [_title, _link, _jobId, _location, _description, _price, _capacity]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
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
              jobLink: _blank(_link),
              jobExternalId: _blank(_jobId),
              roleCategory: _role,
              seniority: _level,
              location: _blank(_location),
              description: _blank(_description),
              price: int.tryParse(_price.text),
              capacity: int.parse(_capacity.text),
            ),
          );
      hapticSuccess();
      ref
        ..invalidate(myOffersProvider)
        ..invalidate(opportunityFeedProvider);
      for (final c in [_title, _link, _jobId, _location, _description]) {
        c.clear();
      }
      if (!mounted) return;
      showToast(context, t.t('post.created'));
      context.push(Paths.opportunity(o.id));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final profile = ref.watch(referrerProfileProvider).valueOrNull;
    final existing = _error == null ? null : existingOpportunityId(_error!);

    Widget picker(String label, String value, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.arrow_drop_down)),
        child: Text(value),
      ),
    );

    return StickyActionScaffold(
      appBar: AppBar(title: Text(t.t('post.title'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsetsDirectional.all(16),
          children: [
            if ((profile?.companyName ?? '').isNotEmpty) ...[
              Row(
                children: [
                  Icon(Icons.business_outlined, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(profile!.companyName!, style: theme.textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (existing != null) ...[
              NoticeBanner(t.t('post.exists'), tone: Tone.info),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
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
            Text(t.t('m.post.dedupTitle'), style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(t.t('post.dedupHint'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            TextFormField(
              controller: _link,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t.t('post.jobLink'), hintText: 'https://'),
              validator: (v) {
                final s = (v ?? '').trim();
                return s.isEmpty || RegExp(r'^https?://\S+$').hasMatch(s) ? null : t.t('m.val.url');
              },
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _jobId,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: '${t.t('post.jobId')} (${t.t('common.optional')})'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            picker(t.t('post.roleCategory'), t.t('roleCat.$_role'), () async {
              final v = await showChoiceSheet<String>(
                context,
                title: t.t('post.roleCategory'),
                options: [for (final r in roleCategories) (r, t.t('roleCat.$r'))],
                selected: _role,
              );
              if (v != null) setState(() => _role = v);
            }),
            const SizedBox(height: 12),
            picker(t.t('post.seniority'), _level == null ? '—' : t.t('seniority.$_level'), () async {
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
            const SizedBox(height: 12),
            TextFormField(
              controller: _location,
              decoration: InputDecoration(
                labelText: '${t.t('opp.location')} (${t.t('common.optional')})',
                hintText: t.t('m.opp.locationHint'),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(labelText: '${t.t('post.description')} (${t.t('common.optional')})', alignLabelWithHint: true),
            ),
            const SizedBox(height: 16),
            PriceCapacityFields(price: _price, capacity: _capacity),
          ],
        ),
      ),
      bottom: BusyButton(label: t.t('m.post.submit'), busy: _busy, onPressed: _submit),
    );
  }
}
