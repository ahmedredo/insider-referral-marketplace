import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';

final referrerProfileProvider = FutureProvider.autoDispose<ReferrerProfile>((ref) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).getReferrerProfile();
});

final myOffersProvider = FutureProvider.autoDispose<List<MyOffer>>((ref) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).myOffers();
});

final commissionsProvider = FutureProvider.autoDispose<List<Commission>>((ref) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).myCommissions();
});

/// What the referrer keeps from [price] (null = the default price), per payout route.
final payoutPreviewProvider = FutureProvider.autoDispose.family<PayoutPreview, num?>(
  (ref, price) => ref.watch(apiProvider).payoutPreview(price: price),
);
