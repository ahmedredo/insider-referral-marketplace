import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';

/// Opens a CV link (Google Drive, OneDrive…) outside the app.
Future<void> openCvLink(BuildContext context, WidgetRef ref, String url) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showToast(context, ref.read(i18nProvider).t('err.generic'), error: true);
}

/// Add or edit a CV link in a bottom sheet. Returns the saved link, or null when cancelled.
Future<Cv?> showCvLinkSheet(BuildContext context, {Cv? existing}) => showModalBottomSheet<Cv>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => _CvLinkSheet(existing: existing),
);

class _CvLinkSheet extends ConsumerStatefulWidget {
  const _CvLinkSheet({this.existing});

  final Cv? existing;

  @override
  ConsumerState<_CvLinkSheet> createState() => _CvLinkSheetState();
}

class _CvLinkSheetState extends ConsumerState<_CvLinkSheet> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.existing?.label);
  late final _url = TextEditingController(text: widget.existing?.url);
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _label.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final e = widget.existing;
      final label = _label.text.trim(), url = _url.text.trim();
      final saved = e == null ? await api.addCv(label, url) : await api.updateCv(e.id, label, url);
      ref.invalidate(candidateProfileProvider);
      hapticSuccess();
      if (mounted) Navigator.pop(context, saved);
    } catch (err) {
      if (mounted) setState(() => _error = err);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final banner = formError(_error, t);
    final c = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // a friendly header: icon bubble, title, one short line
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                      child: Icon(Icons.description_outlined, color: c.brand),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.t(widget.existing == null ? 'cv.add' : 'cv.edit'), style: theme.textTheme.titleLarge),
                          const SizedBox(height: 2),
                          Text(t.t('m.cv.sheet.sub'), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 12)],
                TextFormField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: t.t('cv.url'),
                    hintText: 'https://drive.google.com/…',
                    prefixIcon: const Icon(Icons.link_rounded),
                    suffixIcon: _PasteButton(controller: _url),
                    errorText: fieldError(_error, 'url', t),
                    errorMaxLines: 3,
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.isEmpty) return t.t('m.val.required');
                    return RegExp(r'^https://\S+\.\S+$').hasMatch(s) ? null : t.t('err.INVALID_CV_URL');
                  },
                ),
                const SizedBox(height: 8),
                const _HowToGetTheLink(),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _label,
                  maxLength: 80,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: t.t('cv.label'),
                    hintText: t.t('cv.labelPlaceholder'),
                    prefixIcon: const Icon(Icons.sell_outlined),
                    helperText: t.t('m.cv.labelShort'),
                    counterText: '',
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty ? t.t('m.val.required') : null,
                  onFieldSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 20),
                BusyButton(label: t.t('common.save'), busy: _busy, onPressed: _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pastes the copied link into the field, in one tap.
class _PasteButton extends ConsumerWidget {
  const _PasteButton({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: TextButton(
        onPressed: () async {
          final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
          if (text == null || text.isEmpty) return;
          controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
        },
        child: Text(t.t('m.cv.paste')),
      ),
    );
  }
}

/// "How do I get the link?": three short numbered steps that open on tap, instead of a long hint under the field.
class _HowToGetTheLink extends ConsumerStatefulWidget {
  const _HowToGetTheLink();

  @override
  ConsumerState<_HowToGetTheLink> createState() => _HowToGetTheLinkState();
}

class _HowToGetTheLinkState extends ConsumerState<_HowToGetTheLink> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: _open ? c.surface2 : Colors.transparent,
        borderRadius: AppRadius.sm,
        border: Border.all(color: _open ? c.line : Colors.transparent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: AppRadius.sm,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.help_outline_rounded, size: 18, color: c.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t.t('m.cv.how'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: c.brand, fontWeight: FontWeight.w600),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(Icons.expand_more_rounded, size: 20, color: c.brand),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: AlignmentDirectional.topStart,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 12),
                    child: Column(
                      children: [
                        for (var i = 1; i <= 3; i++)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(top: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                                  child: Text(
                                    t.number(i),
                                    style: theme.textTheme.labelSmall?.copyWith(color: c.brand, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(t.t('m.cv.how.$i'), style: theme.textTheme.bodySmall)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// "My CVs" on the profile (the website's CV links card): named links, open / edit / delete, add up to 5.
class CvLinksCard extends ConsumerStatefulWidget {
  const CvLinksCard(this.cvs, {super.key});

  final List<Cv> cvs;

  @override
  ConsumerState<CvLinksCard> createState() => _CvLinksCardState();
}

class _CvLinksCardState extends ConsumerState<CvLinksCard> {
  int? _deleting;

  Future<void> _add() async {
    final saved = await showCvLinkSheet(context);
    if (saved != null && mounted) showToast(context, ref.read(i18nProvider).t('cv.saved'));
  }

  Future<void> _edit(Cv cv) async {
    final saved = await showCvLinkSheet(context, existing: cv);
    if (saved != null && mounted) showToast(context, ref.read(i18nProvider).t('cv.saved'));
  }

  Future<void> _delete(Cv cv) async {
    final t = ref.read(i18nProvider);
    final ok = await confirmSheet(
      context,
      title: t.t('cv.delete'),
      text: '“${cv.label}” — ${t.t('m.cv.deleteText')}',
      confirmLabel: t.t('cv.delete'),
      cancelLabel: t.t('common.cancel'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = cv.id);
    try {
      await ref.read(apiProvider).deleteCv(cv.id);
      ref.invalidate(candidateProfileProvider);
      hapticSuccess();
      if (mounted) showToast(context, t.t('cv.deleted'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _deleting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final cvs = widget.cvs;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.description_outlined, color: c.brand),
                const SizedBox(width: 8),
                Expanded(child: TitleWithInfo(t.t('cv.title'), info: t.t('cv.intro'))),
                if (cvs.isNotEmpty) ToneChip('${cvs.length} / ${Cv.max}', Tone.muted),
              ],
            ),
            const SizedBox(height: 8),
            if (cvs.isEmpty) _EmptyCvTile(onTap: _add),
            for (final cv in cvs) ...[
              Container(
                decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: AppRadius.sm),
                padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cv.label, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            cv.url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.ltr,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: t.t('cv.open'),
                      icon: const Icon(Icons.open_in_new_rounded, size: 20),
                      onPressed: () => openCvLink(context, ref, cv.url),
                    ),
                    IconButton(tooltip: t.t('cv.edit'), icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(cv)),
                    IconButton(
                      tooltip: t.t('cv.delete'),
                      icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.bad),
                      onPressed: _deleting == cv.id ? null : () => _delete(cv),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 4),
            if (cvs.isEmpty)
              const SizedBox.shrink()
            else if (cvs.length < Cv.max)
              OutlinedButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_link_rounded),
                label: Text(t.t('cv.addAnother')),
              )
            else
              Text(t.t('cv.limit', {'n': Cv.max}), style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// No CV yet: one inviting tile (icon, short title, one line, a plus) that opens the add sheet.
class _EmptyCvTile extends ConsumerWidget {
  const _EmptyCvTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return Semantics(
      button: true,
      child: Material(
        color: c.brandSoft,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.md, side: BorderSide(color: c.brand.withValues(alpha: .35))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 12, 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle),
                  child: Icon(Icons.add_link_rounded, color: c.brandInk, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.t('cv.add'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(t.t('m.cv.empty.text'), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.brand),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks which CV link to send with a request (the website's "Which CV do you want to send?"), with
/// "add a CV link" on the spot. [selected] is null until the user picks one (pre-selected when there is one).
class CvPicker extends ConsumerWidget {
  const CvPicker({super.key, required this.cvs, required this.selected, required this.onChanged, this.errorText});

  final List<Cv> cvs;
  final int? selected;
  final ValueChanged<int> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t.t('cv.which'), style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (cvs.isEmpty) NoticeBanner(t.t('err.CV_REQUIRED'), tone: Tone.info),
        RadioGroup<int>(
          groupValue: selected,
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
          child: Column(
            children: [
              for (final cv in cvs)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 8),
                  // web `label.choice`: a radio option shown as a card, brand-soft when chosen
                  child: Material(
                    color: selected == cv.id ? c.brandSoft : c.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.sm,
                      side: BorderSide(color: selected == cv.id ? c.brand : c.line),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: RadioListTile<int>(
                      value: cv.id,
                      title: Text(cv.label, style: theme.textTheme.titleSmall),
                      subtitle: Text(cv.url, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
                      secondary: IconButton(
                        tooltip: t.t('cv.open'),
                        icon: const Icon(Icons.open_in_new_rounded, size: 20),
                        onPressed: () => openCvLink(context, ref, cv.url),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (errorText != null) ...[
          Text(errorText!, style: theme.textTheme.bodySmall?.copyWith(color: c.bad, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
        ],
        if (cvs.length < Cv.max)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () async {
                final saved = await showCvLinkSheet(context);
                if (saved != null) onChanged(saved.id);
              },
              icon: const Icon(Icons.add_link_rounded),
              label: Text(t.t(cvs.isEmpty ? 'cv.add' : 'cv.addAnother')),
            ),
          ),
      ],
    );
  }
}
