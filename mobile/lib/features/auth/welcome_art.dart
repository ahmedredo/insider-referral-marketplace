import 'package:flutter/material.dart';

/// Decorative only. Leave the whole composition visible at any aspect ratio.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/next-step.webp', fit: BoxFit.contain, height: height, excludeFromSemantics: true);
}

/// The picture on its mint background, up to the edges of the screen, under the status bar.
class WelcomeBlock extends StatelessWidget {
  const WelcomeBlock({super.key, required this.minHeight});

  final double minHeight;

  static const background = Color(0xFFCDEFE0);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      // positioned, so the picture never asks for more room than is left
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 24, bottom: 20),
              child: const WelcomeArt(),
            ),
          ),
        ],
      ),
    ),
  );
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
