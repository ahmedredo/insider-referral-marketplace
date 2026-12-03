import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// The jobs search: a soft pill that lights up with the accent colour while you type. While it's empty and not
/// focused, the hint rolls through examples ("Try “Flutter”") so people see what they can search for.
class JobSearchBar extends ConsumerStatefulWidget {
  const JobSearchBar({super.key, required this.controller, required this.onChanged, required this.onSubmitted, required this.onClear});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  ConsumerState<JobSearchBar> createState() => _JobSearchBarState();
}

class _JobSearchBarState extends ConsumerState<JobSearchBar> {
  static const _examples = 4; // m.search.try0 … try3
  final _focus = FocusNode();
  Timer? _roll;
  int _hint = -1; // -1 = the plain hint, 0… = an example

  @override
  void initState() {
    super.initState();
    _focus.addListener(_restart);
    widget.controller.addListener(_restart);
    _restart(rebuild: false);
  }

  /// Roll the examples only while the box is empty and not being typed in.
  void _restart({bool rebuild = true}) {
    final idle = !_focus.hasFocus && widget.controller.text.isEmpty;
    if (idle && _roll == null) {
      _roll = Timer.periodic(const Duration(milliseconds: 2800), (_) {
        if (mounted) setState(() => _hint = _hint + 1 >= _examples ? -1 : _hint + 1);
      });
    } else if (!idle) {
      _roll?.cancel();
      _roll = null;
      if (_hint != -1) _hint = -1;
    }
    if (rebuild && mounted) setState(() {});
  }

  @override
  void dispose() {
    _roll?.cancel();
    _focus.dispose();
    widget.controller.removeListener(_restart);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final theme = Theme.of(context);
    final focused = _focus.hasFocus;
    final empty = widget.controller.text.isEmpty;
    final still = MediaQuery.disableAnimationsOf(context);
    final hint = _hint < 0 || still ? t.t('m.search.hint') : t.t('m.search.try$_hint');
    final textStyle = theme.textTheme.bodyLarge;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        color: focused ? c.surface : c.surface2,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: focused ? c.brand : c.line, width: focused ? 1.5 : 1),
        boxShadow: [if (focused) BoxShadow(color: c.brand.withValues(alpha: .22), blurRadius: 16, spreadRadius: 1)],
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(Icons.search_rounded, key: ValueKey(focused), size: 22, color: focused ? c.brand : c.muted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                // the rolling hint sits behind the field and slides up to the next example
                if (empty)
                  IgnorePointer(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 380),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, .5),
                            end: Offset.zero,
                          ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                          child: child,
                        ),
                      ),
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: AlignmentDirectional.centerStart, children: [...previous, ?current]),
                      child: Text(
                        hint,
                        key: ValueKey(hint),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle?.copyWith(color: c.faint),
                      ),
                    ),
                  ),
                TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  onTapOutside: (_) => _focus.unfocus(),
                  textInputAction: TextInputAction.search,
                  style: textStyle,
                  cursorColor: c.brand,
                  decoration: InputDecoration(
                    // the visible hint is the rolling one above; this one is for screen readers
                    hintText: t.t('m.search.hint'),
                    hintStyle: const TextStyle(color: Colors.transparent),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
            child: empty
                ? const SizedBox(width: 12)
                : IconButton(
                    key: const ValueKey('clear'),
                    tooltip: t.t('common.cancel'),
                    icon: Icon(Icons.close_rounded, size: 20, color: c.muted),
                    onPressed: widget.onClear,
                  ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
