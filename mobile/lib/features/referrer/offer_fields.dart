import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../common/forms.dart';
import 'referrer_providers.dart';

/// Price + candidate limit (in total or at a time) with a live "you receive …" preview (shared by post, join and
/// edit).
class PriceCapacityFields extends ConsumerStatefulWidget {
  const PriceCapacityFields({super.key, required this.price, required this.capacity, this.minCapacity = 1, this.mode, this.onMode});

  final TextEditingController price;
  final TextEditingController capacity;

  /// How the limit works; shown when [onMode] is given.
  final CapacityMode? mode;
  final ValueChanged<CapacityMode>? onMode;

  /// Already accepted requests: capacity can't go below this.
  final int minCapacity;

  @override
  ConsumerState<PriceCapacityFields> createState() => _PriceCapacityFieldsState();
}

class _PriceCapacityFieldsState extends ConsumerState<PriceCapacityFields> {
  Timer? _debounce;
  num? _previewPrice;

  /// The fee to put back when "Free, no fee" is unticked.
  String _lastFee = '200';

  bool get _free => widget.price.text.trim() == '0';

  @override
  void initState() {
    super.initState();
    _previewPrice = num.tryParse(widget.price.text);
    if (!_free && widget.price.text.trim().isNotEmpty) _lastFee = widget.price.text;
    widget.price.addListener(_priceChanged);
    widget.capacity.addListener(_capacityChanged);
  }

  void _capacityChanged() => setState(() {});

  @override
  void dispose() {
    _debounce?.cancel();
    widget.price.removeListener(_priceChanged);
    widget.capacity.removeListener(_capacityChanged);
    super.dispose();
  }

  void _priceChanged() {
    setState(() {}); // the "Free, no fee" box follows the fee
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _previewPrice = num.tryParse(widget.price.text));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    // 0 is a free referral; empty asks for the default fee
    final preview = ref.watch(payoutPreviewProvider(_previewPrice != null && _previewPrice! >= 0 ? _previewPrice : null));
    final maxPrice = preview.valueOrNull?.maxPrice;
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
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  if (n == null || n < 0) return t.t('m.val.price');
                  if (maxPrice != null && n > maxPrice) return t.t('post.priceTooHigh', {'max': t.number(maxPrice)});
                  return null;
                },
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
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: _free,
          title: Text(t.t('post.noFee')),
          onChanged: (v) {
            if (v ?? false) {
              if (!_free && widget.price.text.trim().isNotEmpty) _lastFee = widget.price.text;
              widget.price.text = '0';
            } else {
              widget.price.text = _lastFee;
            }
          },
        ),
        if (widget.onMode != null) ...[
          const SizedBox(height: 12),
          Semantics(header: true, child: Text(t.t('capacity.how'), style: Theme.of(context).textTheme.titleMedium)),
          const SizedBox(height: 8),
          RadioGroup<CapacityMode>(
            groupValue: widget.mode ?? CapacityMode.total,
            onChanged: (v) => widget.onMode!(v ?? CapacityMode.total),
            child: Column(
              children: [
                for (final m in CapacityMode.values)
                  RadioListTile<CapacityMode>(
                    contentPadding: const EdgeInsetsDirectional.only(end: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    tileColor: m == (widget.mode ?? CapacityMode.total) ? Theme.of(context).colorScheme.primaryContainer : null,
                    dense: true,
                    value: m,
                    title: Text(t.t('capacity.${m.apiName}', {'n': widget.capacity.text.isEmpty ? 'N' : widget.capacity.text})),
                    subtitle: Text(t.t('capacity.${m.apiName}.hint', {'n': widget.capacity.text.isEmpty ? 'N' : widget.capacity.text})),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        preview.when(
          loading: () => const SizedBox(height: 20),
          error: (_, _) => const SizedBox.shrink(),
          data: (p) {
            final small = Theme.of(context).textTheme.bodySmall;
            // a free referral needs no explanation: the box above says it
            if (_free || _previewPrice == 0) return const SizedBox.shrink();
            final tooHigh = p.maxPrice != null && (_previewPrice ?? 0) > p.maxPrice!;
            final scheme = Theme.of(context).colorScheme;
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tooHigh ? scheme.errorContainer : scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(tooHigh ? Icons.error_outline : Icons.payments_outlined, color: tooHigh ? scheme.error : scheme.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tooHigh
                          ? t.t('post.priceTooHigh', {'max': t.number(p.maxPrice)})
                          : t.t('post.net', {'direct': t.number(p.directNet), 'platform': t.number(p.platformNet)}),
                      style: small?.copyWith(color: tooHigh ? scheme.error : scheme.onSurface),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
