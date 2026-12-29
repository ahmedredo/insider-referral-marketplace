import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// The jobs search: one soft field with the filters button inside. The button turns to the accent colour, with a dot,
/// while filters are on.
class JobSearchBar extends ConsumerStatefulWidget {
  const JobSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onFilters,
    this.filtersOn = 0,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onFilters;

  /// How many filters are picked.
  final int filtersOn;

  @override
  ConsumerState<JobSearchBar> createState() => _JobSearchBarState();
}

class _JobSearchBarState extends ConsumerState<JobSearchBar> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.dispose();
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final style = Theme.of(context).textTheme.bodyLarge;
    final on = widget.filtersOn > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      constraints: const BoxConstraints(minHeight: 54),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: AppRadius.sm,
        border: Border.all(color: _focus.hasFocus ? c.brand : c.surface2, width: 1.5),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(Icons.search_rounded, size: 26, color: c.muted),
          const SizedBox(width: 14),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              onTapOutside: (_) => _focus.unfocus(),
              textInputAction: TextInputAction.search,
              style: style,
              cursorColor: c.brand,
              decoration: InputDecoration(
                hintText: t.t('m.search.hint'),
                hintStyle: style?.copyWith(color: c.faint),
                hintMaxLines: 1,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (widget.controller.text.isNotEmpty)
            IconButton(
              tooltip: t.t('common.cancel'),
              icon: Icon(Icons.close_rounded, size: 22, color: c.muted),
              onPressed: widget.onClear,
            ),
          IconButton(
            tooltip: on ? t.t('m.filters.on', {'n': t.number(widget.filtersOn)}) : t.t('m.filters.title'),
            icon: Badge(
              isLabelVisible: on,
              backgroundColor: c.brand,
              child: Icon(Icons.tune_rounded, size: 26, color: on ? c.brand : c.text),
            ),
            onPressed: widget.onFilters,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
