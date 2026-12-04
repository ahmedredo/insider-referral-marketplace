import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import 'sheets.dart';
import 'widgets.dart';

/// `/switch-role?to=REFERRER&next=/…`: switches the session's role on the server, then opens `next`
/// ("/" = that role's home). The route stays here while switching so no page of the old role reacts.
class SwitchRoleScreen extends ConsumerStatefulWidget {
  const SwitchRoleScreen({super.key, required this.to, required this.next});

  final Role? to;
  final String next;

  @override
  ConsumerState<SwitchRoleScreen> createState() => _SwitchRoleScreenState();
}

class _SwitchRoleScreenState extends ConsumerState<SwitchRoleScreen> {
  Object? _error;

  /// Only paths inside the app.
  String get _next => widget.next.startsWith('/') && !widget.next.startsWith('//') ? widget.next : '/';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _switch());
  }

  Future<void> _switch() async {
    final to = widget.to;
    if (to == null || to == Role.admin) {
      if (mounted) context.go('/');
      return;
    }
    setState(() => _error = null);
    try {
      if (ref.read(meProvider)?.role != to) await ref.read(sessionProvider.notifier).switchRole(to);
      await ref.read(appModeProvider.notifier).follow(to);
      hapticSuccess();
      if (mounted) context.go(_next);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: _error == null
          ? Semantics(
              label: t.t('common.loading'),
              child: const Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ErrorView(error: _error!, onRetry: _switch),
                TextButton(onPressed: () => context.go('/'), child: Text(t.t('common.back'))),
              ],
            ),
    );
  }
}

/// "Job seeker · Switch to referring" / "Refer people too" on the profile screens, like the web.
class RoleSwitchCard extends ConsumerWidget {
  const RoleSwitchCard({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref, Role other) async {
    final t = ref.read(i18nProvider);
    final ok = await confirmSheet(
      context,
      title: t.t('mode.addTitle.${other.wire}'),
      text: t.t('mode.addText.${other.wire}'),
      confirmLabel: t.t('mode.add'),
      cancelLabel: t.t('common.cancel'),
    );
    if (ok && context.mounted) context.go(Paths.switchTo(other.wire, '/'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();
    final other = me.role == Role.candidate ? Role.referrer : Role.candidate;
    final holdsOther = me.holds(other);
    final label = holdsOther
        ? t.t(other == Role.referrer ? 'mode.toReferrer' : 'mode.toCandidate')
        : t.t(other == Role.referrer ? 'mode.becomeReferrer' : 'mode.becomeCandidate');

    return Card(
      child: ListTile(
        leading: Icon(other == Role.referrer ? Icons.badge_outlined : Icons.work_outline_rounded),
        title: Text(label),
        subtitle: Text('${t.t('m.mode.now')}: ${t.t('mode.${me.role.wire}')}'),
        trailing: const Icon(Icons.swap_horiz_rounded),
        onTap: () => holdsOther ? context.go(Paths.switchTo(other.wire, '/')) : _add(context, ref, other),
      ),
    );
  }
}
