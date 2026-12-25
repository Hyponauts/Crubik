import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

class ChartReading {
  const ChartReading({
    required this.label,
    required this.value,
    this.color,
    this.share,
  });
  final String label;
  final String value;
  final Color? color;
  final String? share;
}

/// A non-modal overlay keeps the chart available for the next tap.
class ChartInspector extends StatefulWidget {
  const ChartInspector({required this.builder, super.key});

  static void dismiss(BuildContext context) =>
      context.findAncestorStateOfType<_ChartInspectorState>()?._hide();

  final Widget Function(
    void Function(int index, ChartDetails details) show,
    VoidCallback hide,
    int? selected,
  )
  builder;

  @override
  State<ChartInspector> createState() => _ChartInspectorState();
}

class _ChartInspectorState extends State<ChartInspector> {
  final _portal = OverlayPortalController();
  late ChartDetails _details;
  // A dashboard scroll offset must never be restored into its floating details.
  final _contentScroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _contentScroll.dispose();
    super.dispose();
  }

  void _hide() {
    _portal.hide();
    if (mounted && _selected != null) setState(() => _selected = null);
  }

  bool _expanded = false;
  int? _selected;

  void _show(int index, ChartDetails details) {
    if (_portal.isShowing && _selected == index) return;
    setState(() {
      _selected = index;
      _expanded = false;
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
        onTap: _hide,
        child: widget.builder(_show, _hide, _selected),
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
      final width = math.min(390.0, math.max(0.0, size.width - 24));
      final left = (rect.center.dx - width / 2).clamp(0.0, size.width - width);
      final available = math.max(0.0, size.height - safe.vertical - 16);
      final preferred = _expanded
          ? 300.0
          : _details.breakdown == null
          ? 170.0
          : 245.0;
      // When both sides overlap the plot, leave the top of the bars tappable.
      final onTop =
          above > below && (above >= preferred + 14 || below < preferred / 2);
      final space = ((onTop ? above : below) - 14).clamp(
        math.min(preferred, available),
        available,
      );
      final theme = DialogTheme.of(context);
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: .28)),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(
                left: left,
                top: onTop
                    ? safe.top + 8
                    : size.height - safe.bottom - 8 - space,
                bottom: onTop
                    ? size.height - safe.top - 8 - space
                    : safe.bottom + 8,
              ),
              child: Align(
                alignment: onTop ? Alignment.bottomLeft : Alignment.topLeft,
                child: TapRegion(
                  groupId: this,
                  onTapOutside: (_) => _hide(),
                  child: Material(
                    animationDuration: Duration.zero,
                    shape: theme.shape,
                    color: CrubikColors.elevated,
                    elevation: 8,
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      width: width,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 340),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 2, 8, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _details.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Close chart details',
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: _hide,
                                  ),
                                ],
                              ),
                              const Divider(height: 1),
                              Flexible(
                                child: CustomScrollView(
                                  key: ObjectKey(_details),
                                  controller: _contentScroll,
                                  shrinkWrap: true,
                                  primary: false,
                                  slivers: [
                                    SliverPadding(
                                      padding: const EdgeInsets.fromLTRB(
                                        0,
                                        8,
                                        6,
                                        6,
                                      ),
                                      sliver: SliverToBoxAdapter(
                                        child: _details,
                                      ),
                                    ),
                                    if (_details.memberCount > 0) ...[
                                      SliverToBoxAdapter(
                                        child: ListTile(
                                          dense: true,
                                          minTileHeight: 38,
                                          minVerticalPadding: 0,
                                          contentPadding: EdgeInsets.zero,
                                          title: Text(
                                            '${_details.memberCount} contributing ${_details.memberCount == 1 ? "result" : "results"}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                          trailing: Icon(
                                            _expanded
                                                ? Icons.expand_less
                                                : Icons.expand_more,
                                            color: CrubikColors.primaryAccent,
                                          ),
                                          onTap: () => setState(
                                            () => _expanded = !_expanded,
                                          ),
                                        ),
                                      ),
                                      if (_expanded)
                                        SliverList.builder(
                                          itemCount: _details.memberCount,
                                          itemBuilder: _details.memberBuilder!,
                                        ),
                                    ],
                                  ],
                                ),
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
          ),
        ],
      );
    },
  );
}

class ChartDetails extends StatelessWidget {
  const ChartDetails({
    required this.title,
    required this.rows,
    this.total,
    this.breakdown,
    this.memberCount = 0,
    this.memberBuilder,
    super.key,
  });

  final String title;
  final List<ChartReading> rows;
  final String? total;
  final Widget? breakdown;
  final int memberCount;
  final IndexedWidgetBuilder? memberBuilder;

  @override
  Widget build(BuildContext context) {
    final readings = Column(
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
                const SizedBox(width: 4),
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      row.value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                if (row.share != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    row.share!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: CrubikColors.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    if (breakdown == null) return readings;
    return LayoutBuilder(
      builder: (context, box) {
        final size = math.min(152.0, box.maxWidth * .43);
        final pie = SizedBox.square(dimension: size, child: breakdown);
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(280)) {
          return Column(children: [readings, const SizedBox(height: 8), pie]);
        }
        return Row(
          children: [
            Expanded(child: readings),
            const SizedBox(width: 10),
            pie,
          ],
        );
      },
    );
  }
}
