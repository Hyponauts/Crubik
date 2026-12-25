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

/// Compact result links used by both average members and chart contributors.
class HistoryResultRow extends StatelessWidget {
  const HistoryResultRow({
    required this.position,
    required this.date,
    required this.result,
    required this.onTap,
    this.color,
    this.marker,
    this.telemetry,
    this.status,
    this.statusWidth = 0,
    super.key,
  });
  final Widget position;
  final Widget date;
  final String result;
  final VoidCallback? onTap;
  final Color? color;
  final Widget? marker;
  final Widget? telemetry;
  final Widget? status;
  final double statusWidth;
  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final timeWidth = scaler.scale(56);
    const gap = SizedBox(width: 6);
    final timing = SizedBox(
      width: timeWidth,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(
          result,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
        color: color,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final methodWidth = marker == null ? 0.0 : 20.0;
            final leading = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (marker != null) SizedBox(width: methodWidth, child: marker),
                position,
              ],
            );
            const arrow = Icon(Icons.arrow_forward, size: 16);
            final trail = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (telemetry != null) telemetry!,
                Flexible(child: timing),
                gap,
                arrow,
              ],
            );
            // Reserve the status column even for retained solves so the rows stay aligned.
            final minWidth =
                methodWidth +
                scaler.scale(130) +
                statusWidth +
                timeWidth +
                3 * gap.width! +
                16 +
                (telemetry == null ? 0 : 15);
            if (constraints.maxWidth >= minWidth) {
              return Row(
                children: [
                  leading,
                  HistoryPosition.dateGap,
                  Expanded(child: date),
                  gap,
                  if (status != null) ...[status!, gap],
                  trail,
                ],
              );
            }
            return Column(
              children: [
                Row(
                  children: [
                    Flexible(
                      child: FittedBox(fit: BoxFit.scaleDown, child: leading),
                    ),
                    gap,
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: trail,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    SizedBox(width: methodWidth),
                    Expanded(child: date),
                    if (status != null) ...[gap, status!],
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
