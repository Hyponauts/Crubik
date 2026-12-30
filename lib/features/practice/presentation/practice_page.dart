import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../cube/application/cube_connection_controller.dart';
import '../application/charts/dashboard_settings.dart';
import '../application/practice_controller.dart';
import '../application/practice_input_coordinator.dart';
import 'charts/analyze_view.dart';
import 'practice_layout.dart';
import 'widgets/practice_brand.dart';
import 'widgets/practice_connection.dart';
import 'widgets/practice_panel.dart';
import 'widgets/session_settings.dart';
import 'widgets/solve_controls.dart';

enum PracticeDestination { practice, analyze }

/// Coordinates practice/session navigation, input selection, and page chrome.
class PracticePage extends StatefulWidget {
  const PracticePage({
    required this.practiceController,
    required this.inputCoordinator,
    required this.connectionController,
    this.initialDestination = PracticeDestination.practice,
    this.analyzeBuilder,
    this.dashboardSettings,
    super.key,
  });

  final PracticeController practiceController;
  final PracticeInputCoordinator inputCoordinator;
  final CubeConnectionController connectionController;
  final PracticeDestination initialDestination;
  final Widget Function(bool mobile)? analyzeBuilder;
  final DashboardSettings? dashboardSettings;

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  static const _historySaveBannerDelay = Duration(milliseconds: 500);

  late int _selectedIndex = widget.initialDestination.index;
  // Reparent Analyze when the viewport switches between the two Scaffolds.
  final _analyzeKey = GlobalKey();
  final _chartDrafts = ChartDrafts();
  late final _dashboardSettings =
      widget.dashboardSettings ?? DashboardSettings();
  Timer? _historySaveDelay;
  bool _showHistorySaving = false;

  @override
  void initState() {
    super.initState();
    widget.practiceController.addListener(_updateHistorySaveBanner);
    _updateHistorySaveBanner();
  }

  @override
  void didUpdateWidget(PracticePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.practiceController == widget.practiceController) return;

    oldWidget.practiceController.removeListener(_updateHistorySaveBanner);
    _resetHistorySaveBanner();
    widget.practiceController.addListener(_updateHistorySaveBanner);
    _updateHistorySaveBanner();
  }

  void _updateHistorySaveBanner() {
    final practice = widget.practiceController;
    if (!practice.hasPendingHistoryWrites ||
        practice.persistenceError != null) {
      _resetHistorySaveBanner();
    } else if (_historySaveDelay == null && !_showHistorySaving) {
      _historySaveDelay = Timer(_historySaveBannerDelay, () {
        _historySaveDelay = null;
        setState(() => _showHistorySaving = true);
      });
    }
  }

  void _resetHistorySaveBanner() {
    _historySaveDelay?.cancel();
    _historySaveDelay = null;
    _showHistorySaving = false;
  }

  @override
  void dispose() {
    widget.practiceController.removeListener(_updateHistorySaveBanner);
    _resetHistorySaveBanner();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.practiceController,
        widget.connectionController,
      ]),
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop =
                constraints.maxWidth >= CrubikLayout.desktopBreakpoint;
            final timerShortcutEnabled =
                _selectedIndex == 0 &&
                widget.practiceController.inputMode !=
                    PracticeInputMode.unselected &&
                widget.practiceController.pendingSolveReview == null;
            return CallbackShortcuts(
              bindings: timerShortcutEnabled
                  ? {
                      const SingleActivator(LogicalKeyboardKey.space): () =>
                          handlePracticeTimerAction(
                            context,
                            widget.practiceController,
                          ),
                    }
                  : const {},
              child: Focus(
                autofocus: true,
                child: isDesktop
                    ? _buildDesktop(context)
                    : _buildMobile(context),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDesktop(BuildContext context) {
    return Scaffold(
      key: const Key('practice-desktop-layout'),
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Row(
          children: [
            _DesktopNavigation(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (index) =>
                  setState(() => _selectedIndex = index),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _withHistoryStatus(_desktopContent())),
          ],
        ),
      ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    final focusMode =
        _selectedIndex == 0 &&
        widget.practiceController.inputMode != PracticeInputMode.unselected &&
        widget.practiceController.pendingSolveReview == null &&
        widget.practiceController.attemptInProgress;
    return Scaffold(
      key: const Key('practice-mobile-layout'),
      resizeToAvoidBottomInset: false,
      appBar: focusMode
          ? null
          : AppBar(
              titleSpacing: 16,
              title: const FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: PracticeBrand(),
              ),
              actions: [
                PracticeConnectionButton(
                  connection: widget.connectionController,
                  onPressed: _showConnectionDialog,
                  compact: true,
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PracticeSessionButton(
                    practice: widget.practiceController,
                    compact: true,
                  ),
                ),
              ],
            ),
      body: _withHistoryStatus(
        _mobileContent(focusMode: focusMode),
        insetTop: focusMode,
      ),
      bottomNavigationBar: focusMode
          ? null
          : BottomNavigationBar(
              currentIndex: _selectedIndex,
              onTap: (index) => setState(() => _selectedIndex = index),
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.timer_outlined),
                  activeIcon: Icon(Icons.timer),
                  label: 'Practice',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.insights_outlined),
                  activeIcon: Icon(Icons.insights),
                  label: 'Analyze',
                ),
              ],
            ),
    );
  }

  Widget _desktopContent() {
    if (_selectedIndex != 0) {
      return _analyze(mobile: false);
    }
    if (widget.practiceController.inputMode == PracticeInputMode.unselected) {
      return _InputModeChooser(
        desktop: true,
        practice: widget.practiceController,
        connection: widget.connectionController,
        onConnectPressed: _showConnectionDialog,
        onDemoPressed: widget.inputCoordinator.useDemoCube,
      );
    }
    return DesktopPracticeLayout(
      practice: widget.practiceController,
      connection: widget.connectionController,
      onConnectPressed: _showConnectionDialog,
    );
  }

  Widget _mobileContent({required bool focusMode}) {
    if (_selectedIndex != 0) {
      return _analyze(mobile: true);
    }
    if (widget.practiceController.inputMode == PracticeInputMode.unselected) {
      return _InputModeChooser(
        practice: widget.practiceController,
        connection: widget.connectionController,
        onConnectPressed: _showConnectionDialog,
        onDemoPressed: widget.inputCoordinator.useDemoCube,
      );
    }
    final practice = MobilePracticeLayout(
      practice: widget.practiceController,
      connection: widget.connectionController,
    );
    return focusMode ? SafeArea(child: practice) : practice;
  }

  Widget _analyze({required bool mobile}) =>
      widget.analyzeBuilder?.call(mobile) ??
      AnalyzeView(
        key: _analyzeKey,
        drafts: _chartDrafts,
        practice: widget.practiceController,
        settings: _dashboardSettings,
        mobile: mobile,
      );

  Future<void> _showConnectionDialog() async {
    await showPracticeConnectionDialog(
      context,
      practice: widget.practiceController,
      connection: widget.connectionController,
      onUseDemoCube: widget.inputCoordinator.useDemoCube,
      onExitDemo: widget.inputCoordinator.exitDemo,
      onConnect: widget.inputCoordinator.connect,
      onStopDiscovery: widget.inputCoordinator.stopDiscovery,
      onResetCubeState: widget.inputCoordinator.resetCubeStateToSolved,
    );
  }

  Widget _withHistoryStatus(Widget content, {bool insetTop = false}) {
    final practice = widget.practiceController;
    final failed = practice.persistenceError != null;
    final saving = practice.hasPendingHistoryWrites && _showHistorySaving;
    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        if (failed || saving)
          SafeArea(
            top: insetTop,
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: _HistorySaveNotice(
                  failed: failed,
                  onRetry: practice.flushPersistence,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _HistorySaveNotice extends StatelessWidget {
  const _HistorySaveNotice({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = failed
        ? Row(
            children: [
              const Expanded(
                child: Text(
                  'History changes not saved. Keep Crubik open and retry.',
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('RETRY')),
            ],
          )
        : const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('Saving history…'),
          );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Semantics(
        liveRegion: failed,
        child: IgnorePointer(
          ignoring: !failed,
          child: Material(
            color: CrubikColors.elevated,
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: message,
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopNavigation extends StatelessWidget {
  const _DesktopNavigation({
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: MediaQuery.textScalerOf(context).scale(96).clamp(96.0, 168.0),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: PracticeBrandMark(),
          ),
          Expanded(
            child: NavigationRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              labelType: NavigationRailLabelType.all,
              groupAlignment: -0.65,
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.timer_outlined),
                  selectedIcon: Icon(Icons.timer),
                  label: Text('Practice'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights),
                  label: Text('Analyze'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InputModeChooser extends StatelessWidget {
  const _InputModeChooser({
    required this.practice,
    required this.connection,
    required this.onConnectPressed,
    required this.onDemoPressed,
    this.desktop = false,
  });

  final PracticeController practice;
  final CubeConnectionController connection;
  final VoidCallback onConnectPressed;
  final VoidCallback onDemoPressed;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = !desktop && size.width > size.height;
    final maximumContentWidth = compactLandscape ? 760.0 : 560.0;
    final icon = Container(
      width: compactLandscape ? 52 : 64,
      height: compactLandscape ? 52 : 64,
      decoration: BoxDecoration(
        color: CrubikColors.accentIconBackground,
        borderRadius: BorderRadius.circular(compactLandscape ? 16 : 20),
      ),
      child: Icon(
        Icons.view_in_ar_rounded,
        color: CrubikColors.primaryAccent,
        size: compactLandscape ? 28 : 34,
      ),
    );
    final buttons = compactLandscape
        ? Row(
            children: [
              Expanded(child: _connectChoiceButton()),
              const SizedBox(width: 10),
              Expanded(child: _demoChoiceButton()),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: double.infinity, child: _connectChoiceButton()),
              const SizedBox(height: 10),
              SizedBox(width: double.infinity, child: _demoChoiceButton()),
            ],
          );
    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compactLandscape
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          'How do you want to practice?',
          textAlign: compactLandscape ? TextAlign.left : TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        SizedBox(height: compactLandscape ? 4 : 8),
        Text(
          'Connect a supported smart cube to track turns automatically, or use the demo cube with the timer and virtual move controls.',
          textAlign: compactLandscape ? TextAlign.left : TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: CrubikColors.muted),
        ),
        SizedBox(height: compactLandscape ? 12 : 22),
        buttons,
      ],
    );
    final startContent = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maximumContentWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (connection.automaticReconnectPhase !=
              AutomaticReconnectPhase.inactive) ...[
            _AutomaticReconnectCard(connection: connection),
            const SizedBox(height: 12),
          ],
          PracticePanel(
            key: const Key('input-mode-chooser'),
            padding: EdgeInsets.all(compactLandscape ? 18 : 24),
            child: compactLandscape
                ? Row(
                    children: [
                      icon,
                      const SizedBox(width: 18),
                      Expanded(child: details),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [icon, const SizedBox(height: 18), details],
                  ),
          ),
        ],
      ),
    );

    if (!desktop) {
      return SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: startContent,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 22),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: PracticeBrand()),
              PracticeConnectionButton(
                connection: connection,
                onPressed: onConnectPressed,
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: startContent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _connectChoiceButton() => FilledButton.icon(
    key: const Key('connect-smart-cube-choice'),
    onPressed: onConnectPressed,
    icon: const Icon(Icons.bluetooth_searching),
    label: const Text('Connect smart cube'),
  );

  Widget _demoChoiceButton() => OutlinedButton.icon(
    key: const Key('use-demo-cube-choice'),
    onPressed: onDemoPressed,
    icon: const Icon(Icons.science_outlined),
    label: const Text('Use demo cube'),
  );
}

class _AutomaticReconnectCard extends StatelessWidget {
  const _AutomaticReconnectCard({required this.connection});

  final CubeConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final searching =
        connection.automaticReconnectPhase == AutomaticReconnectPhase.searching;
    final cubeName = connection.automaticReconnectDeviceName;
    final action = searching ? 'Looking for' : 'Connecting to';
    final title = '$action ${cubeName ?? 'your recent cube'}';
    final description = searching
        ? 'Automatic reconnect is running in the background.'
        : 'Restoring its live state…';

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('automatic-reconnect-status'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        decoration: BoxDecoration(
          color: CrubikColors.accentStatusBackground,
          border: Border.all(color: CrubikColors.reconnectStatusBorder),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 38,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const SizedBox.square(
                    dimension: 36,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: CrubikColors.primaryAccent,
                    ),
                  ),
                  Icon(
                    searching
                        ? Icons.bluetooth_searching
                        : Icons.bluetooth_connected,
                    color: CrubikColors.primaryAccent,
                    size: 18,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: CrubikColors.muted),
                  ),
                ],
              ),
            ),
            if (searching) ...[
              const SizedBox(width: 6),
              TextButton(
                key: const Key('stop-automatic-reconnect'),
                onPressed: connection.stopAutomaticReconnect,
                child: const Text('Stop'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
