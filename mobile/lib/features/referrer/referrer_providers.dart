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

/// Why the referrer can't post or join jobs right now. A proof waiting for review never blocks them.
enum PostingHoldKind {
  /// An admin rejected a commission proof: upload a new one.
  proofRejected,

  /// A commission has no payment proof yet: send it and upload the proof.
  commissionUnpaid,

  /// Paid directly but the InstaPay number or name is missing: job seekers would have nowhere to pay.
  payoutDetails,
}

class PostingHold {
  const PostingHold(this.kind, [this.commission]);

  final PostingHoldKind kind;
  final Commission? commission;
}

/// What stops posting and joining, most urgent first; null when nothing does (the server checks the same:
/// 409 COMMISSION_PROOF_REJECTED, COMMISSION_UNPAID, PAYOUT_DETAILS_REQUIRED).
final postingHoldProvider = Provider.autoDispose<PostingHold?>((ref) {
  final list = ref.watch(commissionsProvider).valueOrNull ?? const <Commission>[];
  for (final c in list) {
    if (c.status == CommissionStatus.proofRejected) return PostingHold(PostingHoldKind.proofRejected, c);
  }
  for (final c in list) {
    if (c.status == CommissionStatus.pending) return PostingHold(PostingHoldKind.commissionUnpaid, c);
  }
  final p = ref.watch(referrerProfileProvider).valueOrNull;
  if (p != null &&
      p.payoutMode == PayoutMode.direct &&
      ((p.instapayNumber ?? '').trim().isEmpty || (p.instapayName ?? '').trim().isEmpty)) {
    return const PostingHold(PostingHoldKind.payoutDetails);
  }
  return null;
});

/// A server answer that means one of the holds above: refresh what the app knows so the right banner shows.
bool isPostingHoldError(String? code) =>
    code == 'COMMISSION_UNPAID' || code == 'COMMISSION_PROOF_REJECTED' || code == 'PAYOUT_DETAILS_REQUIRED';

/// What the referrer keeps from [price] (null = the default price), per payout route.
final payoutPreviewProvider = FutureProvider.autoDispose.family<PayoutPreview, num?>(
  (ref, price) => ref.watch(apiProvider).payoutPreview(price: price),
);
