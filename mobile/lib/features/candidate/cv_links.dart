import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/simple.dart';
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
                Text(t.t(widget.existing == null ? 'cv.add' : 'cv.edit'), style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(t.t('m.cv.sheet.sub'), style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RevealLink(label: t.t('m.cv.how'), open: _open, onTap: () => setState(() => _open = !_open)),
        Reveal(
          open: _open,
          child: Column(
            children: [
              for (var i = 1; i <= 3; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 26, child: Text(t.number(i), style: theme.textTheme.labelLarge?.copyWith(color: context.colors.brand))),
                      Expanded(child: Text(t.t('m.cv.how.$i'), style: theme.textTheme.bodyMedium)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "My CVs": named links. Tap one to open it; its menu edits or deletes it. Up to 5.
class MyCvsPage extends ConsumerStatefulWidget {
  const MyCvsPage({super.key});

  @override
  ConsumerState<MyCvsPage> createState() => _MyCvsPageState();
}

class _MyCvsPageState extends ConsumerState<MyCvsPage> {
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

  Future<void> _menu(Cv cv) async {
    final t = ref.read(i18nProvider);
    final run = await showModalBottomSheet<VoidCallback>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 8),
              child: Text(cv.label, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            NavRow(
              icon: Icons.open_in_new_rounded,
              title: t.t('cv.open'),
              onTap: () => Navigator.pop(ctx, () => openCvLink(context, ref, cv.url)),
            ),
            NavRow(icon: Icons.edit_outlined, title: t.t('cv.edit'), onTap: () => Navigator.pop(ctx, () => _edit(cv))),
            NavRow(
              icon: Icons.delete_outline_rounded,
              title: t.t('cv.delete'),
              color: ctx.colors.bad,
              onTap: () => Navigator.pop(ctx, () => _delete(cv)),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (mounted) run?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final profile = ref.watch(candidateProfileProvider);
    final cvs = profile.valueOrNull?.cvs;
    return StickyActionScaffold(
      appBar: AppBar(actions: [InfoTip(t.t('cv.intro'), title: t.t('cv.title')), const SizedBox(width: 12)]),
      body: ListView(
        padding: const EdgeInsetsDirectional.only(bottom: 24),
        children: [
          PageHead(t.t('cv.title'), subtitle: t.t(cvs != null && cvs.isEmpty ? 'm.cv.empty.text' : 'm.cvs.sub')),
          const SizedBox(height: 12),
          if (cvs == null && profile.hasError)
            ErrorView(error: profile.error!, onRetry: () => ref.invalidate(candidateProfileProvider))
          else if (cvs == null)
            const Padding(padding: EdgeInsets.all(pagePadding), child: Skeleton(height: 56))
          else ...[
            for (final cv in cvs)
              PlainRow(
                padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, 12, 12),
                leading: Icon(Icons.description_outlined, color: c.brand, size: 28),
                title: cv.label,
                titleDirection: textDirOf(cv.label),
                subtitle: Text(cv.url, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
                trailing: _deleting == cv.id
                    ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                    : IconButton(
                        tooltip: t.t('m.posts.more'),
                        icon: Icon(Icons.more_horiz_rounded, color: c.muted),
                        onPressed: () => _menu(cv),
                      ),
                onTap: () => openCvLink(context, ref, cv.url),
              ),
            if (cvs.length >= Cv.max)
              Padding(
                padding: const EdgeInsets.all(pagePadding),
                child: Text(t.t('cv.limit', {'n': Cv.max}), style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ],
      ),
      bottom: cvs == null || cvs.length >= Cv.max
          ? null
          : FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: Text(t.t(cvs.isEmpty ? 'cv.add' : 'cv.addAnother')),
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
        Text(t.t('cv.which'), style: theme.textTheme.labelLarge),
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
                  child: Material(
                    color: selected == cv.id ? c.brandSoft : c.surface2,
                    borderRadius: AppRadius.md,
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
          Text(errorText!, style: theme.textTheme.bodySmall?.copyWith(color: c.bad)),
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
