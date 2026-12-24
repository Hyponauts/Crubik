import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'practice_panel.dart';

typedef ChartReading = ({String label, String value, Color? color});

/// A non-modal overlay keeps the chart available for the next tap.
class ChartInspector extends StatefulWidget {
  const ChartInspector({required this.builder, super.key});

  static void dismiss(BuildContext context) =>
      context.findAncestorStateOfType<_ChartInspectorState>()?._portal.hide();

  final Widget Function(
    void Function(int index, ChartDetails details) show,
    VoidCallback hide,
  )
  builder;

  @override
  State<ChartInspector> createState() => _ChartInspectorState();
}

class _ChartInspectorState extends State<ChartInspector> {
  final _portal = OverlayPortalController();
  late ChartDetails _details;

  int? _selected;

  void _show(int index, ChartDetails details) {
    if (_portal.isShowing && _selected == index) return;
    setState(() {
      _selected = index;
      _details = details;
    });
    _portal.show();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    child: TapRegion(
      groupId: this,
      child: GestureDetector(
        onTap: _portal.hide,
        child: widget.builder(_show, _portal.hide),
      ),
    ),
    overlayChildBuilder: (context, info) {
      final rect = MatrixUtils.transformRect(
        info.childPaintTransform,
        Offset.zero & info.childSize,
      );
      final size = info.overlaySize;
      final safe = MediaQuery.paddingOf(context);
      final above = rect.top - safe.top;
      final below = size.height - safe.bottom - rect.bottom;
      final width = math.min(324.0, math.max(0.0, size.width - 24));
      final left = (rect.center.dx - width / 2).clamp(0.0, size.width - width);
      final onTop = above > below;
      final available = math.max(0.0, size.height - safe.vertical - 16);
      final space = (math.max(above, below) - 14).clamp(
        math.min(130.0, available),
        available,
      );
      final theme = DialogTheme.of(context);
      return Padding(
        padding: EdgeInsets.only(
          left: left,
          top: onTop ? safe.top + 8 : size.height - safe.bottom - 8 - space,
          bottom: onTop ? size.height - safe.top - 8 - space : safe.bottom + 8,
        ),
        child: Align(
          alignment: onTop ? Alignment.bottomLeft : Alignment.topLeft,
          child: TapRegion(
            groupId: this,
            onTapOutside: (_) => _portal.hide(),
            child: Material(
              shape: theme.shape,
              color: theme.backgroundColor,
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: width,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: PageStorage(
                    bucket: PageStorageBucket(),
                    child: SingleChildScrollView(
                      key: ObjectKey(_details),
                      padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: PracticeSectionLabel(_details.title),
                              ),
                              IconButton(
                                tooltip: 'Close chart details',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: _portal.hide,
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _details,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class ChartDetails extends StatelessWidget {
  const ChartDetails({
    required this.title,
    required this.rows,
    this.total,
    this.footer,
    super.key,
  });

  final String title;
  final List<ChartReading> rows;
  final String? total;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (total != null)
        Text(
          total!,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(color: CrubikColors.primaryAccent),
        ),
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              if (row.color != null) ...[
                Icon(Icons.circle, size: 8, color: row.color),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  row.label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  row.value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      if (footer != null) footer!,
    ],
  );
}
