import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Two letters for a company's badge: "Asset Technology Group" -> "AT", "E&" -> "E&".
String companyInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) return words.first.characters.take(2).toString().toUpperCase();
  return (words[0].characters.first + words[1].characters.first).toUpperCase();
}

/// Keep a company recognizable across job, request and post lists.
class CompanyBadge extends StatelessWidget {
  const CompanyBadge(this.company, {super.key});

  final String company;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final palette = [(c.brandSoftInk, c.brandSoft), (c.info, c.infoSoft), (c.warn, c.warnSoft), (c.good, c.goodSoft)];
    final initials = companyInitials(company);
    final (ink, background) = palette[initials.runes.first % palette.length];
    return ExcludeSemantics(
      child: Container(
        width: 44,
        height: 44,
        padding: const EdgeInsets.all(6),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background, borderRadius: AppRadius.sm),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initials,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(color: ink, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
