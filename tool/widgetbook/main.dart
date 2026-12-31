import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import 'preview.dart';
import 'charts/charts_preview.dart';

void main() => runApp(const CrubikWidgetbook());

class CrubikWidgetbook extends StatelessWidget {
  const CrubikWidgetbook({super.key});

  @override
  Widget build(BuildContext context) {
    return Widgetbook.material(
      themeMode: ThemeMode.dark,
      initialRoute: '/?path=charts-design/dashboard',
      addons: [
        ViewportAddon(crubikViewports),
        TextScaleAddon(min: 1, max: 2, divisions: 4),
      ],
      directories: [
        WidgetbookComponent(
          name: 'Practice',
          useCases: [
            _story('Input selection', PreviewScenario.input),
            _story('Demo cube ready', PreviewScenario.demo),
            _story('Smart scramble in progress', PreviewScenario.scramble),
            _story('Wrong turn recovery', PreviewScenario.wrongTurn),
            _story('Needs a solved cube', PreviewScenario.unsolved),
            _story('Inspection', PreviewScenario.inspection),
            _story('Solve in progress', PreviewScenario.solving),
            _story('Solve complete', PreviewScenario.finish),
          ],
        ),
        WidgetbookComponent(
          name: 'Analyze',
          useCases: [
            _story('Single, Ao5, Ao12 and Ao100', PreviewScenario.history),
            _story('Empty history', PreviewScenario.emptyHistory),
          ],
        ),
        WidgetbookComponent(
          name: 'Charts design',
          useCases: [
            _chartsStory('Dashboard', ChartsStory.dashboard),
            _chartsStory('Explore – solve time', ChartsStory.explore),
            _chartsStory('Explore – filtered F2L', ChartsStory.filtered),
            _chartsStory('Explore – adaptive buckets', ChartsStory.buckets),
            _chartsStory('History', ChartsStory.history),
            _chartsStory('No telemetry', ChartsStory.noTelemetry),
            _chartsStory('Empty session', ChartsStory.empty),
          ],
        ),
        WidgetbookComponent(
          name: 'Dialogs',
          useCases: [
            _story('Smart cube discovery', PreviewScenario.discovery),
            _story('Connected smart cube', PreviewScenario.connected),
            _story('Session settings', PreviewScenario.sessions),
          ],
        ),
      ],
    );
  }
}

WidgetbookUseCase _story(String name, PreviewScenario scenario) =>
    WidgetbookUseCase(
      name: name,
      builder: (_) =>
          CrubikPreview(key: ValueKey(scenario), scenario: scenario),
    );

WidgetbookUseCase _chartsStory(String name, ChartsStory story) =>
    WidgetbookUseCase(
      name: name,
      builder: (_) => CrubikPreview(
        key: ValueKey(story),
        scenario: PreviewScenario.history,
        chartsStory: story,
      ),
    );

const crubikViewports = [
  ViewportData(
    name: 'Phone portrait (390 × 844)',
    width: 390,
    height: 844,
    pixelRatio: 3,
    platform: TargetPlatform.android,
    safeAreas: EdgeInsets.only(top: 24, bottom: 16),
  ),
  ViewportData(
    name: 'Phone landscape (844 × 390)',
    width: 844,
    height: 390,
    pixelRatio: 3,
    platform: TargetPlatform.android,
    safeAreas: EdgeInsets.only(left: 24, right: 24, bottom: 12),
  ),
  ViewportData(
    name: 'Wide phone landscape (932 × 430)',
    width: 932,
    height: 430,
    pixelRatio: 3,
    platform: TargetPlatform.android,
    safeAreas: EdgeInsets.only(left: 24, right: 24, bottom: 12),
  ),
  ViewportData(
    name: 'Compact phone portrait (320 × 568)',
    width: 320,
    height: 568,
    pixelRatio: 2,
    platform: TargetPlatform.android,
  ),
  ViewportData(
    name: 'Desktop web (1366 × 900)',
    width: 1366,
    height: 900,
    pixelRatio: 1,
    platform: TargetPlatform.macOS,
  ),
  Viewports.none,
];
