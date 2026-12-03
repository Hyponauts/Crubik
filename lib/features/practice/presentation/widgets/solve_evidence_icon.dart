import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

class SolveEvidenceIcon extends StatelessWidget {
  const SolveEvidenceIcon({
    required this.icon,
    required this.label,
    required this.highlighted,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Icon(
      icon,
      size: 15,
      color: highlighted ? CrubikColors.primaryAccent : CrubikColors.muted,
    ),
  );
}
