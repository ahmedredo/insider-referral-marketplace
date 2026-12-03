import 'package:flutter/material.dart';

/// Single-choice list in a bottom sheet. Returns the chosen value, [clearValue] for "any", or null when dismissed.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  T? selected,
  String? anyLabel,
  T? clearValue,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .6,
      maxChildSize: .9,
      builder: (ctx, scroll) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
              child: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  if (anyLabel != null)
                    ListTile(
                      title: Text(anyLabel),
                      trailing: selected == null ? const Icon(Icons.check) : null,
                      selected: selected == null,
                      onTap: () => Navigator.pop(ctx, clearValue),
                    ),
                  for (final (value, label) in options)
                    ListTile(
                      title: Text(label),
                      trailing: value == selected ? const Icon(Icons.check) : null,
                      selected: value == selected,
                      onTap: () => Navigator.pop(ctx, value),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Confirmation as a bottom sheet that says exactly what happens. Returns true on confirm.
Future<bool> confirmSheet(
  BuildContext context, {
  required String title,
  required String text,
  required String confirmLabel,
  required String cancelLabel,
  bool destructive = false,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(text),
            const SizedBox(height: 24),
            FilledButton(
              style: destructive ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmLabel),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel)),
          ],
        ),
      ),
    ),
  );
  return ok ?? false;
}

void showToast(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
