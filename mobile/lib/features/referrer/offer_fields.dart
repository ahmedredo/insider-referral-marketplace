import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';
import '../common/forms.dart';
import 'referrer_providers.dart';

/// Price + capacity inputs with a live "you receive …" preview (shared by post, join and edit).
class PriceCapacityFields extends ConsumerStatefulWidget {
  const PriceCapacityFields({super.key, required this.price, required this.capacity, this.minCapacity = 1});

  final TextEditingController price;
  final TextEditingController capacity;

  /// Already accepted requests: capacity can't go below this.
  final int minCapacity;

  @override
  ConsumerState<PriceCapacityFields> createState() => _PriceCapacityFieldsState();
}

class _PriceCapacityFieldsState extends ConsumerState<PriceCapacityFields> {
  Timer? _debounce;
  num? _previewPrice;

  @override
  void initState() {
    super.initState();
    _previewPrice = num.tryParse(widget.price.text);
    widget.price.addListener(_priceChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.price.removeListener(_priceChanged);
    super.dispose();
  }

  void _priceChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _previewPrice = num.tryParse(widget.price.text));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final preview = ref.watch(payoutPreviewProvider(_previewPrice != null && _previewPrice! > 0 ? _previewPrice : null));
    final digits = [DigitsOnlyFormatter(max: 6)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: widget.price,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t.t('post.price')),
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? t.t('m.val.price') : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: widget.capacity,
                keyboardType: TextInputType.number,
                inputFormatters: [DigitsOnlyFormatter(max: 3)],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t.t('m.post.capacityShort'), helperText: t.t('post.capacity'), helperMaxLines: 3),
                validator: (v) {
                  final n = int.tryParse(v ?? '') ?? 0;
                  if (n < widget.minCapacity || n < 1 || n > 500) {
                    return t.t('m.val.capacity', {'min': t.number(widget.minCapacity < 1 ? 1 : widget.minCapacity)});
                  }
                  return null;
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        preview.when(
          loading: () => const SizedBox(height: 20),
          error: (_, _) => const SizedBox.shrink(),
          data: (p) => Text(
            t.t('post.net', {'direct': t.number(p.directNet), 'platform': t.number(p.platformNet)}),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
