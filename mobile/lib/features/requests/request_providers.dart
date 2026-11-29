import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';

/// The signed-in user's requests (candidate: their own; referrer: incoming). Rebuilt for another user.
final myRequestsProvider = FutureProvider.autoDispose<List<RequestView>>((ref) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).listRequests(size: 100);
});

/// Filter chips of the referrer's incoming list (filtered on the server).
enum IncomingFilter {
  active([
    RequestStatus.requested,
    RequestStatus.underReview,
    RequestStatus.accepted,
    RequestStatus.referred,
    RequestStatus.interviewScheduled,
    RequestStatus.paid,
  ]),
  toReview([RequestStatus.requested, RequestStatus.underReview]),
  inProgress([RequestStatus.accepted, RequestStatus.referred, RequestStatus.interviewScheduled, RequestStatus.paid]),
  all(null);

  const IncomingFilter(this.statuses);

  final List<RequestStatus>? statuses;
}

final incomingRequestsProvider = FutureProvider.autoDispose.family<List<RequestView>, IncomingFilter>((ref, f) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).listRequests(status: f.statuses, size: 100);
});

/// A request's timeline (the request itself: requestDetailProvider).
final historyProvider = FutureProvider.autoDispose.family<List<HistoryEntry>, int>((ref, id) => ref.watch(apiProvider).requestHistory(id));
