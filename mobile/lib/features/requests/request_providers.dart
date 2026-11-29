import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';

/// The signed-in user's requests (candidate: their own; referrer: incoming). Rebuilt for another user.
final myRequestsProvider = FutureProvider.autoDispose<List<RequestView>>((ref) {
  ref.watch(meProvider.select((m) => m?.id));
  return ref.watch(apiProvider).listRequests(size: 100);
});
