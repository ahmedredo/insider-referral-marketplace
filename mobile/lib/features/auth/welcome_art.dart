import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Decorative only. Leave the whole composition visible at any aspect ratio.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/next-step.webp', fit: BoxFit.contain, height: height, excludeFromSemantics: true);
}

/// A tilted document, with a different detail for each side of the marketplace.
class RoleArt extends StatelessWidget {
  const RoleArt({super.key, required this.icon, required this.detail, required this.height});

  final IconData icon, detail;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: FittedBox(
          child: SizedBox(
            width: 260,
            height: 214,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                ),
                Transform.rotate(
                  angle: -.12,
                  child: Container(
                    width: 126,
                    height: 152,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: c.surface,
                      border: Border.all(color: c.lineStrong),
                      borderRadius: AppRadius.md,
                      boxShadow: [BoxShadow(color: c.brand.withValues(alpha: .2), offset: const Offset(8, 8))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 42, color: c.brand),
                        const SizedBox(height: 8),
                        for (final width in [86.0, 74.0, 46.0])
                          Container(
                            width: width,
                            height: 7,
                            margin: const EdgeInsets.only(top: 10),
                            decoration: BoxDecoration(color: c.lineStrong, borderRadius: AppRadius.sm),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 31,
                  bottom: 26,
                  child: CircleAvatar(
                    backgroundColor: const Color(0xffffd476),
                    radius: 33,
                    child: Icon(detail, size: 38, color: AppColors.light.text),
                  ),
                ),
                const Positioned(left: 14, top: 47, child: Icon(Icons.auto_awesome, color: Color(0xffff9347), size: 32)),
                Positioned(right: 33, top: 22, child: Icon(Icons.star_rounded, color: c.brand, size: 24)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the welcome content centred, with room to scroll on short screens and at large text sizes.
class WelcomeBody extends StatelessWidget {
  const WelcomeBody({super.key, required this.children, this.center = true});

  final List<Widget> children;
  final bool center;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, size) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: size.maxHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}
