import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Keeps the date aligned across a history list as its row numbers grow.
class HistoryPosition extends StatelessWidget {
  const HistoryPosition({
    required this.position,
    required this.width,
    super.key,
  });

  final int position;
  final double width;

  static const dateGap = SizedBox(width: 12);

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium?.copyWith(
        color: CrubikColors.muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static double widthFor(BuildContext context, int largestPosition) {
    final painter = TextPainter(
      text: TextSpan(text: '#$largestPosition', style: _style(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Text(
      '#$position',
      maxLines: 1,
      textAlign: TextAlign.end,
      style: _style(context),
    ),
  );
}
