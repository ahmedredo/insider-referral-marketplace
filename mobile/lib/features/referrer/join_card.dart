import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';
import 'commission_hold_banner.dart';
import 'offer_fields.dart';
import 'referrer_providers.dart';

/// "Join as a referrer" on an opportunity: verified referrer of the same company without an offer on it yet.
class JoinOpportunityCard extends ConsumerStatefulWidget {
  const JoinOpportunityCard({super.key, required this.opportunity});

  final Opportunity opportunity;

  @override
  ConsumerState<JoinOpportunityCard> createState() => _JoinOpportunityCardState();
}

class _JoinOpportunityCardState extends ConsumerState<JoinOpportunityCard> {
  final _form = GlobalKey<FormState>();
  final _price = TextEditingController(text: '200');
  final _capacity = TextEditingController(text: '10');
  CapacityMode _mode = CapacityMode.total;
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_busy || !_form.currentState!.validate()) return;
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await ref
          .read(apiProvider)
          .joinOpportunity(
            widget.opportunity.id,
            price: int.tryParse(_price.text),
            capacity: int.parse(_capacity.text),
            capacityMode: _mode,
          );
      hapticSuccess();
      ref
        ..invalidate(myOffersProvider)
        ..invalidate(offersProvider(widget.opportunity.id));
      if (mounted) showToast(context, t.t('post.joined'));
    } catch (e) {
      if (isPostingHoldError(ApiError.of(e).code)) {
        ref
          ..invalidate(commissionsProvider)
          ..invalidate(referrerProfileProvider);
      }
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final profile = ref.watch(referrerProfileProvider).valueOrNull;
    final offers = ref.watch(myOffersProvider).valueOrNull;
    final o = widget.opportunity;
    final hold = ref.watch(postingHoldProvider);
    final canJoin =
        profile != null &&
        offers != null &&
        profile.verified &&
        profile.companyId == o.companyId &&
        o.status == OpportunityStatus.open &&
        !offers.any((m) => m.opportunity.id == o.id && m.status != OfferStatus.deleted);
    if (!canJoin) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.t('post.join'), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(t.t('m.post.joinText'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              if (hold != null)
                PostingHoldBanner(hold: hold)
              else ...[
                PriceCapacityFields(price: _price, capacity: _capacity, mode: _mode, onMode: (m) => setState(() => _mode = m)),
                const SizedBox(height: 12),
                BusyButton(label: t.t('post.join'), busy: _busy, onPressed: _join),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
