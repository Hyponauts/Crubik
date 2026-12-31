import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../solve_export_file_stub.dart'
    if (dart.library.io) '../solve_export_file_io.dart'
    as export_file;
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../application/practice_controller.dart';
import '../../domain/solve_method.dart';

class PracticeSessionButton extends StatelessWidget {
  const PracticeSessionButton({
    required this.practice,
    this.compact = false,
    super.key,
  });

  final PracticeController practice;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('session-settings-button'),
      onPressed: practice.canConfigureSession
          ? () => showPracticeSessionDialog(context, practice: practice)
          : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: CrubikColors.text,
        side: const BorderSide(color: CrubikColors.border),
        backgroundColor: CrubikColors.surface,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: 11,
        ),
      ),
      icon: const Icon(Icons.tune, size: 18),
      label: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: compact ? 104 : 180),
        child: Text(
          practice.selectedSession.name,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

Future<void> showPracticeSessionDialog(
  BuildContext context, {
  required PracticeController practice,
}) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (context) => _PracticeSessionDialog(practice: practice),
);

class _PracticeSessionDialog extends StatefulWidget {
  const _PracticeSessionDialog({required this.practice});

  final PracticeController practice;

  @override
  State<_PracticeSessionDialog> createState() => _PracticeSessionDialogState();
}

class _PracticeSessionDialogState extends State<_PracticeSessionDialog> {
  late final TextEditingController _nameController;
  String? _editingSessionId;

  PracticeController get practice => widget.practice;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    practice.addListener(_handlePracticeChanged);
    _syncName();
  }

  @override
  void dispose() {
    practice.removeListener(_handlePracticeChanged);
    _nameController.dispose();
    super.dispose();
  }

  void _handlePracticeChanged() {
    if (!mounted) return;
    _syncName();
    setState(() {});
  }

  void _syncName() {
    final session = practice.selectedSession;
    if (_editingSessionId == session.id) return;
    _editingSessionId = session.id;
    _nameController.text = session.name;
  }

  @override
  Widget build(BuildContext context) {
    final session = practice.selectedSession;
    final method = session.method;
    return Dialog(
      insetPadding: const EdgeInsets.all(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            key: const Key('session-settings-scroll'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.tune, color: CrubikColors.primaryAccent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'SESSION SETTINGS',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                      tooltip: 'Close session settings',
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const _FieldLabel('SESSION'),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: KeyedSubtree(
                        key: ValueKey('session-selector-${session.id}'),
                        child: DropdownButtonFormField<String>(
                          key: const Key('session-selector'),
                          isExpanded: true,
                          initialValue: session.id,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final item in practice.sessions)
                              DropdownMenuItem(
                                value: item.id,
                                child: Text(item.name),
                              ),
                          ],
                          onChanged: (id) {
                            if (id != null) practice.selectSession(id);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      key: const Key('create-session-button'),
                      onPressed: _createSession,
                      icon: const Icon(Icons.add),
                      tooltip: 'Create session',
                    ),
                    const SizedBox(width: 4),
                    IconButton.outlined(
                      key: const Key('delete-session-button'),
                      onPressed: practice.sessions.length > 1
                          ? _deleteSession
                          : null,
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete session',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SolveExportButton(
                  key: const Key('export-solves-button'),
                  practice: practice,
                ),
                const SizedBox(height: 12),
                const _FieldLabel('NAME'),
                const SizedBox(height: 7),
                TextField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (name) =>
                      practice.updateSelectedSession(name: name),
                  onTapOutside: (_) => practice.updateSelectedSession(
                    name: _nameController.text,
                  ),
                ),
                const SizedBox(height: 16),
                const _FieldLabel('SOLVE METHOD'),
                const SizedBox(height: 7),
                DropdownButtonFormField<SolveMethodPreset>(
                  key: const Key('solve-method-selector'),
                  isExpanded: true,
                  initialValue: method.preset,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final preset in SolveMethodPreset.values)
                      DropdownMenuItem(
                        value: preset,
                        child: Text(preset.label),
                      ),
                  ],
                  onChanged: (preset) {
                    if (preset == null) return;
                    practice.updateSelectedSession(
                      method: SolveMethodConfig.preset(preset),
                    );
                  },
                ),
                if (method.preset == SolveMethodPreset.custom) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 280,
                    child: _CustomStagesEditor(
                      stages: method.stages,
                      onChanged: (stages) => practice.updateSelectedSession(
                        method: SolveMethodConfig(
                          preset: SolveMethodPreset.custom,
                          customStages: stages,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _createSession() async {
    var inputName = 'New session';
    final name = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('CREATE SESSION'),
        content: TextFormField(
          key: const Key('create-session-name'),
          initialValue: inputName,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'NAME'),
          onChanged: (value) => inputName = value,
          onFieldSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            key: const Key('confirm-create-session'),
            onPressed: () => Navigator.of(context).pop(inputName),
            child: const Text('CREATE'),
          ),
        ],
      ),
    );
    if (!mounted ||
        name == null ||
        name.trim().isEmpty ||
        !practice.canConfigureSession) {
      return;
    }
    practice.createSession(name: name);
  }

  Future<void> _deleteSession() async {
    final session = practice.selectedSession;
    final delete = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('DELETE SESSION?'),
        content: Text('This removes “${session.name}” and all of its solves.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: CrubikColors.danger),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (mounted &&
        delete == true &&
        practice.selectedSession.id == session.id) {
      practice.deleteSelectedSession();
    }
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: CrubikColors.muted,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  );
}

class _CustomStagesEditor extends StatelessWidget {
  const _CustomStagesEditor({required this.stages, required this.onChanged});

  final List<SolveStageKind> stages;
  final ValueChanged<List<SolveStageKind>> onChanged;

  @override
  Widget build(BuildContext context) {
    final available = SolveStageKind.values
        .where((stage) => !stages.contains(stage))
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _FieldLabel('STEPS')),
            PopupMenuButton<SolveStageKind>(
              enabled: available.isNotEmpty,
              tooltip: 'Add step',
              onSelected: (stage) => onChanged([...stages, stage]),
              itemBuilder: (context) => [
                for (final stage in available)
                  PopupMenuItem(value: stage, child: Text(stage.label)),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text('ADD STEP'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Flexible(
          child: ReorderableListView.builder(
            key: const Key('custom-stages-list'),
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            itemCount: stages.length,
            onReorderItem: (oldIndex, newIndex) {
              final reordered = List<SolveStageKind>.of(stages);
              final stage = reordered.removeAt(oldIndex);
              reordered.insert(newIndex, stage);
              onChanged(reordered);
            },
            itemBuilder: (context, index) {
              final stage = stages[index];
              return ListTile(
                key: ValueKey(stage),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: ReorderableDragStartListener(
                  key: Key('stage-drag-${stage.serializedValue}'),
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.drag_handle, size: 18),
                  ),
                ),
                title: Text(stage.label),
                trailing: IconButton(
                  onPressed: stages.length > 1
                      ? () => onChanged(
                          stages.where((item) => item != stage).toList(),
                        )
                      : null,
                  icon: const Icon(Icons.close, size: 17),
                  tooltip: 'Remove ${stage.label}',
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SolveExportButton extends StatefulWidget {
  const _SolveExportButton({required this.practice, super.key});

  final PracticeController practice;

  @override
  State<_SolveExportButton> createState() => _SolveExportButtonState();
}

class _SolveExportButtonState extends State<_SolveExportButton> {
  bool _isExporting = false;

  Future<void> _copyExport() async {
    if (_isExporting || !widget.practice.hasSolves) return;
    setState(() => _isExporting = true);
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final saved = await export_file.saveSolveExportFile(widget.practice);
        if (!mounted || !saved) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Session history saved as Crubik JSON')),
        );
        return;
      }

      final export = await widget.practice.exportJson();
      await Clipboard.setData(ClipboardData(text: export));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Session history copied as Crubik JSON')),
      );
    } catch (error) {
      if (!mounted) return;
      final reason = switch (error) {
        PlatformException(code: 'export_interrupted') =>
          'Export was interrupted. Please try again.',
        PlatformException(code: 'export_picker_failed') =>
          'Could not open the Android file picker.',
        PlatformException(code: 'export_destination_failed') =>
          'Could not write to that location. Try saving to Downloads.',
        PlatformException(code: 'export_prepare_failed') =>
          'Could not prepare the export file. Check available storage.',
        _ => 'Could not export the session.',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$reason Your local history was not changed.')),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actionable = widget.practice.hasSolves && !_isExporting
        ? _copyExport
        : null;
    final icon = _isExporting
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                ? Icons.file_download_outlined
                : Icons.copy_all_outlined,
            size: 18,
          );
    return Semantics(
      liveRegion: _isExporting,
      label: _isExporting ? 'Exporting solve history' : null,
      child: OutlinedButton.icon(
        onPressed: actionable,
        icon: icon,
        label: Text(
          _isExporting
              ? 'Exporting…'
              : !kIsWeb && defaultTargetPlatform == TargetPlatform.android
              ? 'EXPORT SESSION'
              : 'COPY SESSION JSON',
        ),
      ),
    );
  }
}
