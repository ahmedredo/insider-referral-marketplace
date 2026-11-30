import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../candidate/candidate_profile_screen.dart' show interestsProvider;
import '../common/sheets.dart';
import '../common/widgets.dart';

/// "Tell me about new jobs at {company}": a company-only interest (like the web), saved right away.
class FollowCompanyButton extends ConsumerStatefulWidget {
  const FollowCompanyButton(this.o, {super.key});

  final Opportunity o;

  @override
  ConsumerState<FollowCompanyButton> createState() => _FollowCompanyButtonState();
}

class _FollowCompanyButtonState extends ConsumerState<FollowCompanyButton> {
  bool _busy = false;

  static bool _isFollow(Interest i, int companyId) => i.companyId == companyId && i.roleCategory == null && i.seniority == null;

  Future<void> _toggle(List<Interest> list) async {
    final t = ref.read(i18nProvider);
    final interests = ref.read(interestsProvider.notifier);
    final index = list.indexWhere((i) => _isFollow(i, widget.o.companyId));
    setState(() => _busy = true);
    try {
      if (index >= 0) {
        await interests.removeAt(index);
      } else {
        await interests.add(Interest(companyId: widget.o.companyId));
      }
      hapticSuccess();
      if (mounted) showToast(context, t.t(index >= 0 ? 'common.saved' : 'opp.followed'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final list = ref.watch(interestsProvider).valueOrNull;
    if (list == null) return const SizedBox.shrink();
    final following = list.any((i) => _isFollow(i, widget.o.companyId));
    final label = t.t(following ? 'opp.unfollowCompany' : 'opp.followCompany', {'company': widget.o.companyName});
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: following
          ? OutlinedButton.icon(
              onPressed: _busy ? null : () => _toggle(list),
              icon: const Icon(Icons.notifications_off_outlined),
              label: Text(label),
            )
          : FilledButton.tonalIcon(
              onPressed: _busy ? null : () => _toggle(list),
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(label),
            ),
    );
  }
}
