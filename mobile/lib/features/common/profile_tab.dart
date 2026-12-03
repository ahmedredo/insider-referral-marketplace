import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../candidate/candidate_profile_screen.dart';
import '../referrer/referrer_profile_screen.dart';

/// The Profile tab: your job-seeker profile (CVs, points, alerts) with the referrer side as one card in it.
/// Older referrer-only accounts see the referrer profile.
class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me != null && !me.holds(Role.candidate) && me.holds(Role.referrer)) return const ReferrerProfileScreen(inTab: true);
    return const CandidateProfileScreen();
  }
}
