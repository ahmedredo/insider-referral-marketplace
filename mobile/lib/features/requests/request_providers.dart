import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';

/// The requests the signed-in user sent as a job seeker. Rebuilt for another user.
final myRequestsProvider = FutureProvider.autoDispose<List<RequestView>>((ref) {
  ref.watch(sessionKeyProvider);
  return ref.watch(apiProvider).listRequests(as: Role.candidate, size: 100);
});

/// Filters of the referrer's incoming list (filtered on the server).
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
  ref.watch(sessionKeyProvider);
  return ref.watch(apiProvider).listRequests(as: Role.referrer, status: f.statuses, size: 100);
});

/// A request's timeline (the request itself: requestDetailProvider).
final historyProvider = FutureProvider.autoDispose.family<List<HistoryEntry>, int>((ref, id) => ref.watch(apiProvider).requestHistory(id));

/// Requests in these statuses have (or will have) a payment, once no interview confirmation is pending.
const paymentStage = {RequestStatus.interviewScheduled, RequestStatus.paid, RequestStatus.completed};

/// The payment of a request, or null while there is none yet (404).
final paymentProvider = FutureProvider.autoDispose.family<Payment?, int>((ref, requestId) async {
  try {
    return await ref.watch(apiProvider).getPayment(requestId);
  } on ApiError catch (e) {
    if (e.status == 404) return null;
    rethrow;
  }
});

/// What the Requests tab lists: job hunting shows the active ones or all, referring one of the four filters.
final showAllRequestsProvider = StateProvider<bool>((ref) => false);
final incomingFilterProvider = StateProvider<IncomingFilter>((ref) => IncomingFilter.active);
