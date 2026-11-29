import 'package:flutter/material.dart';

import '../common/forms.dart';

/// Six code boxes backed by one invisible text field, so typing auto-advances and
/// paste / SMS autofill (`oneTimeCode`) fill all boxes at once. Codes always read left-to-right.
class OtpField extends StatefulWidget {
  const OtpField({
    super.key,
    required this.controller,
    required this.onCompleted,
    required this.semanticLabel,
    this.focusNode,
    this.errorText,
    this.enabled = true,
    this.length = 6,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onCompleted;
  final String semanticLabel;
  final String? errorText;
  final bool enabled;
  final int length;

  @override
  State<OtpField> createState() => _OtpFieldState();
}

class _OtpFieldState extends State<OtpField> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.removeListener(_rebuild);
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _changed() {
    setState(() {});
    final v = widget.controller.text;
    if (v.length == widget.length) widget.onCompleted(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = widget.controller.text;
    final hasError = widget.errorText != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.length; i++)
                      Container(
                        width: 48,
                        height: 56,
                        margin: const EdgeInsetsDirectional.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            width: _focus.hasFocus && i == text.length.clamp(0, widget.length - 1) ? 2 : 1,
                            color: hasError
                                ? scheme.error
                                : (_focus.hasFocus && i == text.length.clamp(0, widget.length - 1) ? scheme.primary : scheme.outline),
                          ),
                        ),
                        child: Text(
                          i < text.length ? text[i] : '',
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
              // the real input: transparent, on top of the boxes (taps focus it, long-press pastes)
              Positioned.fill(
                child: Semantics(
                  label: widget.semanticLabel,
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focus,
                    enabled: widget.enabled,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [DigitsOnlyFormatter(max: widget.length)],
                    showCursor: false,
                    enableSuggestions: false,
                    autocorrect: false,
                    style: const TextStyle(color: Colors.transparent, fontSize: 1),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(widget.errorText!, textAlign: TextAlign.center, style: TextStyle(color: scheme.error)),
            ),
          ),
      ],
    );
  }
}
