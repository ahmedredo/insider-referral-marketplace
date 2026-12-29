import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../common/link_chain.dart';
import '../common/simple.dart';
import '../requests/request_providers.dart';
import 'offer_fields.dart';
import 'referrer_providers.dart';
import '../common/wide_layout.dart';
import '../common/brand.dart';

class MyOffersScreen extends ConsumerWidget {
  const MyOffersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(myOffersProvider);
    return StickyActionScaffold(
      appBar: brandAppBar(
        title: t.t('m.nav.myPosts'),
        // every chat on my posts: who wrote and about which post
        actions: const [ChatsAction()],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 88),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(myOffersProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => ref.refresh(myOffersProvider.future),
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    MessageView(icon: Icons.post_add_rounded, text: t.t('m.offers.empty')),
                  ],
                )
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.only(top: 4, bottom: 16),
                  // on a laptop the posts sit in columns
                  itemCount: gridRows(list.length, cardColumns(context, minCard: 380, max: 2)),
                  itemBuilder: (_, i) => gridRow(list, i, cardColumns(context, minCard: 380, max: 2), _OfferCard.new),
                ),
        ),
      ),
      bottom: FilledButton.icon(
        onPressed: () => context.push(Paths.referrerPost),
        icon: const Icon(Icons.add_rounded),
        label: Text(t.t('m.posts.post')),
      ),
    );
  }
}

/// What can be done with one of my posts.
enum _PostAction { see, edit, clear, delete }

/// One of my posts: the job, how many got an interview, and one link of the chain each. The rest is behind "…".
class _OfferCard extends ConsumerStatefulWidget {
  const _OfferCard(this.o);

  final MyOffer o;

  @override
  ConsumerState<_OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends ConsumerState<_OfferCard> {
  bool _busy = false;

  MyOffer get o => widget.o;

  /// Runs [call], which returns the success message.
  Future<void> _do(Future<String> Function() call) async {
    setState(() => _busy = true);
    try {
      final okText = await call();
      hapticSuccess();
      ref
        ..invalidate(myOffersProvider)
        ..invalidate(incomingRequestsProvider);
      if (mounted) showToast(context, okText);
    } catch (e) {
      if (mounted) showToast(context, ref.read(i18nProvider).error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(I18n t) async {
    final saved = await showModalBottomSheet<(int, int, CapacityMode)>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _EditOfferSheet(o),
    );
    if (saved == null) return;
    await _do(() async {
      await ref.read(apiProvider).updateOffer(o.offerId, price: saved.$1, capacity: saved.$2, capacityMode: saved.$3);
      return t.t('common.saved');
    });
  }

  Future<void> _clear(I18n t) async {
    final ok = await confirmSheet(
      context,
      title: t.t('offers.clear'),
      text: '${t.t('offers.clearConfirm')}\n\n${_postFate(t)}',
      confirmLabel: t.t('offers.clear'),
      cancelLabel: t.t('common.cancel'),
      destructive: true,
    );
    if (!ok) return;
    await _do(() async {
      final r = await ref.read(apiProvider).clearOffer(o.offerId);
      return '${t.t('offers.cleared', {'n': t.number(r.closedRequests)})}\n${_done(t, r.postRemoved, r.othersReferring)}';
    });
  }

  Future<void> _delete(I18n t) async {
    final ok = await confirmSheet(
      context,
      title: t.t('offers.delete'),
      text: '${t.t('offers.deleteConfirm')}\n\n${_postFate(t)}',
      confirmLabel: t.t('offers.delete'),
      cancelLabel: t.t('common.cancel'),
      destructive: true,
    );
    if (!ok) return;
    await _do(() async {
      final r = await ref.read(apiProvider).deleteOffer(o.offerId);
      return _done(t, r.postRemoved, r.othersReferring);
    });
  }

  /// What happens to the post: it stays while colleagues still refer on it.
  String _postFate(I18n t) => t.t(o.othersReferring > 0 ? 'offers.postStays' : 'offers.postGoes', {'n': t.number(o.othersReferring)});

  static String _done(I18n t, bool postRemoved, int others) =>
      t.t(postRemoved ? 'offers.removedPost' : 'offers.keptPost', {'n': t.number(others)});

  String get _countKey => o.capacityMode == CapacityMode.atATime ? 'offers.inProgress' : 'offers.accepted';

  bool get _live => o.status == OfferStatus.open || o.status == OfferStatus.full;

  Future<void> _more(I18n t) async {
    final action = await showModalBottomSheet<_PostAction>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _PostSheet(o, live: _live),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _PostAction.see:
        context.push(Paths.opportunity(o.opportunity.id));
      case _PostAction.edit:
        await _edit(t);
      case _PostAction.clear:
        await _clear(t);
      case _PostAction.delete:
        await _delete(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final count = t.t(_countKey, {'n': t.number(o.acceptedCount), 'cap': t.number(o.capacity)});
    // a big limit shows as ten links
    final links = o.capacity.clamp(1, 10);
    final done = o.capacity <= 10 ? o.acceptedCount.clamp(0, links) : (o.acceptedCount * links / o.capacity).ceil().clamp(0, links);
    return PlainRow(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 14, 14, 20),
      title: o.opportunity.title,
      titleDirection: textDirOf(o.opportunity.title),
      subtitle: Text(_live ? count : t.t('offers.status.${o.status.wire}')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OfferChatsButton(offerId: o.offerId, title: o.opportunity.title, company: o.opportunity.companyName),
          _busy
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : IconButton(
                  tooltip: t.t('m.posts.more'),
                  icon: Icon(Icons.more_horiz_rounded, color: context.colors.muted),
                  onPressed: () => _more(t),
                ),
        ],
      ),
      below: _live
          ? Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: LinkChain(count: links, done: done, label: count),
            )
          : null,
      onTap: () => context.push(Paths.opportunity(o.opportunity.id)),
    );
  }
}

/// "…" on a post: its fee and date, then what can be done with it.
class _PostSheet extends ConsumerWidget {
  const _PostSheet(this.o, {required this.live});

  final MyOffer o;
  final bool live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: c.muted);
    Widget row(IconData icon, String title, _PostAction action, {Color? color}) =>
        NavRow(icon: icon, title: title, color: color, onTap: () => Navigator.pop(context, action));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(o.opportunity.title, textDirection: textDirOf(o.opportunity.title), style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    t.list([t.price(o.price), if (o.createdAt != null) t.t('m.posts.posted', {'t': t.date(o.createdAt, withTime: false)})]),
                    style: muted,
                  ),
                  if (live && o.othersReferring > 0)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(top: 4),
                      child: Text(
                        t.t(o.othersReferring == 1 ? 'offers.othersOne' : 'offers.others', {'n': t.number(o.othersReferring)}),
                        style: muted,
                      ),
                    ),
                ],
              ),
            ),
            row(Icons.work_outline_rounded, t.t('m.posts.see'), _PostAction.see),
            if (live) ...[
              row(Icons.edit_outlined, t.t('m.posts.edit'), _PostAction.edit),
              row(Icons.done_all_rounded, t.t('offers.clear'), _PostAction.clear),
              row(Icons.delete_outline_rounded, t.t('offers.delete'), _PostAction.delete, color: c.bad),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditOfferSheet extends ConsumerStatefulWidget {
  const _EditOfferSheet(this.o);

  final MyOffer o;

  @override
  ConsumerState<_EditOfferSheet> createState() => _EditOfferSheetState();
}

class _EditOfferSheetState extends ConsumerState<_EditOfferSheet> {
  final _form = GlobalKey<FormState>();
  late final _price = TextEditingController(text: widget.o.price.round().toString());
  late final _capacity = TextEditingController(text: widget.o.capacity.toString());
  late CapacityMode _mode = widget.o.capacityMode;

  @override
  void dispose() {
    _price.dispose();
    _capacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.t('offers.edit'), style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              PriceCapacityFields(
                price: _price,
                capacity: _capacity,
                // switching the mode recounts on the server, so only the current mode's count is known here
                minCapacity: _mode == widget.o.capacityMode ? widget.o.acceptedCount : 1,
                mode: _mode,
                onMode: (m) => setState(() => _mode = m),
              ),
              const SizedBox(height: 8),
              Text(t.t('m.offers.priceNote'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  if (_form.currentState!.validate()) Navigator.pop(context, (int.parse(_price.text), int.parse(_capacity.text), _mode));
                },
                child: Text(t.t('common.save')),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
            ],
          ),
        ),
      ),
    );
  }
}
