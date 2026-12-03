import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';

final referrerProfileProvider = FutureProvider.autoDispose<ReferrerProfile>((ref) {
  ref.watch(sessionKeyProvider);
  return ref.watch(apiProvider).getReferrerProfile();
});

final myOffersProvider = FutureProvider.autoDispose<List<MyOffer>>((ref) {
  ref.watch(sessionKeyProvider);
  return ref.watch(apiProvider).myOffers();
});

final commissionsProvider = FutureProvider.autoDispose<List<Commission>>((ref) {
  ref.watch(sessionKeyProvider);
  return ref.watch(apiProvider).myCommissions();
});

/// The first commission the referrer still has to send (no proof yet). While there is one, posting and joining
/// opportunities is blocked (409 COMMISSION_UNPAID).
final unpaidCommissionProvider = Provider.autoDispose<Commission?>((ref) {
  final list = ref.watch(commissionsProvider).valueOrNull ?? const <Commission>[];
  for (final c in list) {
    if (c.status == CommissionStatus.pending) return c;
  }
  return null;
});

/// What the referrer keeps from [price] (null = the default price), per payout route.
final payoutPreviewProvider = FutureProvider.autoDispose.family<PayoutPreview, num?>(
  (ref, price) => ref.watch(apiProvider).payoutPreview(price: price),
);
