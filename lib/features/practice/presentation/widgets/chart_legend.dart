import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

typedef ChartLegendEntry = ({Color color, String label});

/// The index refers to the original series, including those hidden by the user.
class ChartLegend extends StatelessWidget {
  const ChartLegend({
    required this.items,
    this.isVisible,
    this.onToggle,
    super.key,
  });

  final List<ChartLegendEntry> items;
  final bool Function(int index)? isVisible;
  final ValueChanged<int>? onToggle;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.start,
    spacing: onToggle == null ? 12 : 4,
    runSpacing: 4,
    children: [
      for (final (index, item) in items.indexed)
        _LegendEntry(
          item: item,
          visible: isVisible?.call(index) ?? true,
          onTap: onToggle == null ? null : () => onToggle!(index),
        ),
    ],
  );
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    required this.item,
    required this.visible,
    required this.onTap,
  });
  final ChartLegendEntry item;
  final bool visible;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: visible ? item.color : Colors.transparent,
            border: visible ? null : Border.all(color: item.color, width: 1.5),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            item.label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: visible ? CrubikColors.text : CrubikColors.muted,
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return row;
    return Semantics(
      toggled: visible,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(
              color: visible
                  ? item.color.withValues(alpha: .55)
                  : CrubikColors.border,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: row,
          ),
        ),
      ),
    );
  }
}
