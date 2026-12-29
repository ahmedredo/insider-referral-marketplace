import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Two letters for a company's badge: "Asset Technology Group" -> "AT", "E&" -> "E&".
String companyInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) return words.first.characters.take(2).toString().toUpperCase();
  return (words[0].characters.first + words[1].characters.first).toUpperCase();
}

/// The company's two letters on one calm tint, the same in every list. [size] 48 in lists.
class CompanyBadge extends StatelessWidget {
  const CompanyBadge(this.company, {super.key, this.size = 48, this.background});

  final String company;
  final double size;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background ?? c.brandSoft, borderRadius: const BorderRadius.all(Radius.circular(14))),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            companyInitials(company),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: c.brandSoftInk),
          ),
        ),
      ),
    );
  }
}
