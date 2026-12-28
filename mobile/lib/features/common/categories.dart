import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'sheets.dart';
import 'taxonomy_pickers.dart';
import 'widgets.dart';

/// The main job categories (field codes) the signed-in person works in. The Jobs tab starts filtered to them.
final myCategoriesProvider = FutureProvider<List<String>>((ref) async {
  if (ref.watch(sessionKeyProvider) == null) return const [];
  return ref.watch(apiProvider).myCategories();
});

/// Up to this many categories, like the server.
const maxCategories = 5;

/// A friendly icon for each main field; anything new gets a generic briefcase.
IconData categoryIcon(String code) => switch (code) {
  'software-and-it' => Icons.code_rounded,
  'data-and-ai' => Icons.insights_rounded,
  'engineering' => Icons.precision_manufacturing_outlined,
  'architecture-and-construction' => Icons.architecture_rounded,
  'product-and-project-management' => Icons.view_kanban_outlined,
  'design-and-creative' => Icons.palette_outlined,
  'marketing-and-communications' => Icons.campaign_outlined,
  'sales-and-business-development' => Icons.trending_up_rounded,
  'finance-and-accounting' => Icons.account_balance_outlined,
  'human-resources' => Icons.groups_2_outlined,
  'operations-and-supply-chain' => Icons.local_shipping_outlined,
  'business-strategy-and-consulting' => Icons.lightbulb_outline_rounded,
  'customer-service-and-support' => Icons.support_agent_rounded,
  'healthcare-and-medical' => Icons.medical_services_outlined,
  'science-and-research' => Icons.science_outlined,
  'legal-and-compliance' => Icons.gavel_rounded,
  'education-and-training' => Icons.school_outlined,
  'media-content-and-languages' => Icons.translate_rounded,
  'hospitality-and-tourism' => Icons.room_service_outlined,
  'skilled-trades-and-technicians' => Icons.handyman_outlined,
  _ => Icons.work_outline_rounded,
};

/// "Software & IT, Design & Creative" for [codes], in the order given.
String categoryNames(Taxonomy? tx, List<String> codes, I18n t) => t.list(codes.map((c) => tx?.field(c)?.name ?? c));

/// "What's your line of work?": every main field as a big tile (icon, name, and a few of its specializations so
/// people can tell which one is theirs). Pick up to five. Only whole fields are picked, never specializations.
/// [welcome]: right after sign-up (a "Skip for now", and [next] opens afterwards).
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key, this.welcome = false, this.next});

  final bool welcome;
  final String? next;

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  Set<String>? _picked;
  bool _busy = false;
  Object? _error;

  void _leave() {
    if (widget.next != null) {
      context.go(widget.next!);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(Paths.opportunities);
    }
  }

  Future<void> _save(List<String> order) async {
    final t = ref.read(i18nProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // keep the taxonomy's order, so the names read the same everywhere
      final codes = [for (final c in order) if (_picked!.contains(c)) c];
      await ref.read(apiProvider).saveMyCategories(codes);
      hapticSuccess();
      ref.invalidate(myCategoriesProvider);
      if (!mounted) return;
      showToast(context, t.t(codes.isEmpty ? 'm.cat.cleared' : 'm.cat.saved'));
      _leave();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggle(String code) {
    final t = ref.read(i18nProvider);
    setState(() {
      if (_picked!.contains(code)) {
        _picked!.remove(code);
      } else if (_picked!.length >= maxCategories) {
        showToast(context, t.t('m.cat.max', {'n': maxCategories}), error: true);
      } else {
        _picked!.add(code);
        HapticFeedback.selectionClick();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final tx = ref.watch(taxonomyProvider);
    final mine = ref.watch(myCategoriesProvider);
    if (_picked == null && mine.hasValue) _picked = {...mine.value!};

    final appBar = AppBar(
      automaticallyImplyLeading: !widget.welcome,
      actions: [
        if (widget.welcome) TextButton(onPressed: _busy ? null : _leave, child: Text(t.t('m.cat.skip'))),
      ],
    );
    if (tx.hasError) {
      return Scaffold(appBar: appBar, body: ErrorView(error: tx.error!, onRetry: () => reloadTaxonomy(ref)));
    }
    if (!tx.hasValue || _picked == null) {
      return Scaffold(appBar: appBar, body: const SkeletonList(count: 4, cardHeight: 90));
    }
    final fields = [for (final f in tx.value!.fields) if (f.code != 'other') f];
    final n = _picked!.length;

    return StickyActionScaffold(
      appBar: appBar,
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      t.t('m.cat.title'),
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(t.t('m.cat.sub', {'n': maxCategories}), style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                  if (_error != null) ...[const SizedBox(height: 12), NoticeBanner(t.error(_error!))],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
            sliver: SliverList.separated(
              itemCount: fields.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final f = fields[i];
                return _CategoryTile(field: f, on: _picked!.contains(f.code), onTap: () => _toggle(f.code));
              },
            ),
          ),
        ],
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              key: ValueKey(n),
              n == 0 ? t.t('m.cat.noneYet') : t.t('m.cat.count', {'n': n, 'max': maxCategories}),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
            ),
          ),
          const SizedBox(height: 8),
          BusyButton(
            label: t.t(widget.welcome ? 'm.cat.showJobs' : 'common.save'),
            busy: _busy,
            // after sign-up at least one is needed (they can skip instead); in the profile, none clears them
            onPressed: widget.welcome && n == 0 ? null : () => _save([for (final f in fields) f.code]),
          ),
        ],
      ),
    );
  }
}

/// One field: a round icon, the name, and three of its specializations as a hint. Tinted and ticked when picked.
class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({required this.field, required this.on, required this.onTap});

  final JobField field;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final examples = field.specializations.take(3).map((s) => s.name).toList();
    final more = field.specializations.length - examples.length;
    final hint = t.dots([
      ...examples,
      if (more > 0) t.t('m.cat.more'),
    ]);
    const radius = BorderRadius.all(Radius.circular(16));
    return Semantics(
      button: true,
      selected: on,
      label: '${field.name}. $hint',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: on ? c.brandSoft : c.surface,
          borderRadius: radius,
          border: Border.all(color: on ? c.brand : c.line, width: on ? 1.8 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: on ? c.brand : c.surface2, shape: BoxShape.circle),
                    child: Icon(categoryIcon(field.code), size: 22, color: on ? c.brandInk : c.brand),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(field.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        if (hint.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            hint,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: c.muted, height: 1.3),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                    child: on
                        ? Container(
                            key: const ValueKey('on'),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle),
                            child: Icon(Icons.check_rounded, size: 16, color: c.brandInk),
                          )
                        : Container(
                            key: const ValueKey('off'),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.lineStrong, width: 1.5)),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "My fields" on the profile: the picked categories as chips, and a button to change them.
class MyCategoriesCard extends ConsumerWidget {
  const MyCategoriesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final tx = ref.watch(taxonomyProvider).valueOrNull;
    final mine = ref.watch(myCategoriesProvider).valueOrNull ?? const <String>[];
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.interests_outlined, color: c.brand),
                const SizedBox(width: 8),
                Expanded(child: Text(t.t('m.cat.card'), style: theme.textTheme.titleMedium)),
                TextButton(
                  onPressed: () => context.push(Paths.categories),
                  child: Text(t.t(mine.isEmpty ? 'm.cat.pick' : 'm.cat.change')),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: mine.isEmpty
                  ? Text(t.t('m.cat.cardEmpty'), style: theme.textTheme.bodySmall?.copyWith(color: c.muted))
                  : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final code in mine)
                          Chip(
                            avatar: Icon(categoryIcon(code), size: 16, color: c.brand),
                            label: Text(tx?.field(code)?.name ?? code),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
