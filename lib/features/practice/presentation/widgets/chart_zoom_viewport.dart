import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Keeps scale and position local to the plot rather than the saved dashboard.
class ChartZoomViewport extends StatefulWidget {
  const ChartZoomViewport({required this.builder, super.key});

  final Widget Function(FlTransformationConfig transformation, int labelScale)
  builder;

  @override
  State<ChartZoomViewport> createState() => _ChartZoomViewportState();
}

class _ChartZoomViewportState extends State<ChartZoomViewport> {
  final _transform = TransformationController();
  bool _isZoomed = false;
  int _labelScale = 1;
  int _resetVersion = 0;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    final scale = _transform.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.001;
    final labelScale = scale.floor();
    if (zoomed == _isZoomed && labelScale == _labelScale) return;
    setState(() {
      _isZoomed = zoomed;
      _labelScale = labelScale;
    });
  }

  void _resetZoom() {
    // Replace the viewer so an in-flight pinch or swipe animation cannot
    // overwrite the reset transform on its next frame.
    setState(() => _resetVersion++);
    _transform.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final canZoom =
        MediaQuery.sizeOf(context).width < CrubikLayout.desktopBreakpoint ||
        switch (Theme.of(context).platform) {
          TargetPlatform.android || TargetPlatform.iOS => true,
          _ => false,
        };
    if (!canZoom) {
      return widget.builder(const FlTransformationConfig(), 1);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          hint: _isZoomed
              ? 'Swipe horizontally to see more'
              : 'Pinch with two fingers to zoom',
          child: KeyedSubtree(
            key: ValueKey(_resetVersion),
            child: widget.builder(
              FlTransformationConfig(
                scaleAxis: FlScaleAxis.horizontal,
                maxScale: 8,
                panEnabled: _isZoomed,
                transformationController: _transform,
              ),
              _labelScale,
            ),
          ),
        ),
        if (_isZoomed)
          PositionedDirectional(
            top: 0,
            end: 0,
            child: IconButton.filledTonal(
              tooltip: 'Reset chart zoom',
              icon: const Icon(Icons.zoom_out_map, size: 18),
              onPressed: _resetZoom,
            ),
          ),
      ],
    );
  }
}
