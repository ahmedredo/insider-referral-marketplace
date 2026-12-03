import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/app_mode.dart';
import '../candidate/candidate_profile_screen.dart';
import '../referrer/referrer_profile_screen.dart';

/// The Profile tab: your job-seeker profile (CVs, points, alerts) with the referrer side as one card in it.
/// Older referrer-only accounts see the referrer profile.
class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    // referring: how job seekers see me, payouts, company; job hunting: my CV and job search
    final referring = ref.watch(appModeProvider) == AppMode.referring;
    if (me != null && me.holds(Role.referrer) && (referring || !me.holds(Role.candidate))) {
      return const ReferrerProfileScreen(inTab: true);
    }
    return const CandidateProfileScreen();
  }
}
