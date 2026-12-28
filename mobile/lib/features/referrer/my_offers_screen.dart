import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../common/company_badge.dart';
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
    return Scaffold(
      appBar: brandAppBar(
        title: t.t('offers.title'),
        actions: [
          // every chat on my posts: who wrote and about which post
          const ChatsAction(),
          IconButton(tooltip: t.t('nav.post'), icon: const Icon(Icons.add), onPressed: () => context.push(Paths.referrerPost)),
        ],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 150),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(myOffersProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => ref.refresh(myOffersProvider.future),
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    MessageView(
                      icon: Icons.local_offer_outlined,
                      text: t.t('m.offers.empty'),
                      actionLabel: t.t('nav.post'),
                      onAction: () => context.push(Paths.referrerPost),
                    ),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.all(16),
                  // on a laptop the cards sit in a grid
                  itemCount: gridRows(list.length, cardColumns(context, minCard: 380, max: 2)),
                  separatorBuilder: (_, _) => const SizedBox(height: 16),
                  itemBuilder: (_, i) => gridRow(list, i, cardColumns(context, minCard: 380, max: 2), _OfferCard.new),
                ),
        ),
      ),
    );
  }
}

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

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final live = o.status == OfferStatus.open || o.status == OfferStatus.full;
    final fill = o.capacity == 0 ? 0.0 : (o.acceptedCount / o.capacity).clamp(0.0, 1.0);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CompanyBadge(o.opportunity.companyName),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: () => context.push(Paths.opportunity(o.opportunity.id)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.opportunity.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text(t.dots([o.opportunity.companyName, t.date(o.createdAt, withTime: false)]), style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ToneChip(t.t('offers.status.${o.status.wire}'), o.status == OfferStatus.open ? Tone.good : Tone.muted),
            const Divider(height: 24),
            Row(
              children: [
                Text(t.price(o.price), style: theme.textTheme.titleMedium?.copyWith(color: context.colors.brand)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(t.t(_countKey, {'n': t.number(o.acceptedCount), 'cap': t.number(o.capacity)}), textAlign: TextAlign.end),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Semantics(
              label: t.t(_countKey, {'n': o.acceptedCount, 'cap': o.capacity}),
              excludeSemantics: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: fill, minHeight: 8, backgroundColor: context.colors.mutedSoft),
              ),
            ),
            if (live && o.othersReferring > 0) ...[
              const SizedBox(height: 8),
              Text(
                t.t(o.othersReferring == 1 ? 'offers.othersOne' : 'offers.others', {'n': t.number(o.othersReferring)}),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 14),
            OfferConversationsRow(offerId: o.offerId, title: o.opportunity.title, company: o.opportunity.companyName),
            if (live) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : () => _edit(t),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(t.t('offers.edit')),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _clear(t),
                    icon: const Icon(Icons.done_all),
                    label: Text(t.t('offers.clear')),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _delete(t),
                    icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                    label: Text(t.t('offers.delete'), style: TextStyle(color: theme.colorScheme.error)),
                  ),
                ],
              ),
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
              OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
            ],
          ),
        ),
      ),
    );
  }
}
