// Moonfin+: a small question with a few answers, for the remote: the first answer has the focus.

import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../ui/widgets/focusable_dialog_row.dart';
import '../ui/widgets/overlay_sheet.dart';

Future<T?> plusChoose<T>(
  BuildContext context, {
  required String title,
  required String text,
  required List<(T, IconData, String)> choices,
}) => showFocusRestoringDialog<T>(
  context: context,
  builder: (context) => Dialog(
    backgroundColor: Colors.transparent,
    child: Container(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minWidth: 340, maxWidth: 460),
      decoration: BoxDecoration(
        color: AppColorScheme.surface.withValues(alpha: 0.95),
        borderRadius: AppRadius.circular(20),
        border: Border.fromBorderSide(ThemeRegistry.active.borders.chipBorder),
      ),
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
          child: Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColorScheme.onSurface)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
          child: Text(text, style: TextStyle(fontSize: 15, height: 1.4, color: AppColorScheme.onSurface.withValues(alpha: 0.7))),
        ),
        for (final (i, (value, icon, label)) in choices.indexed)
          FocusableDialogRow(icon: icon, label: label, autofocus: i == 0, onTap: () => Navigator.pop(context, value)),
      ]),
    ),
  ),
);
