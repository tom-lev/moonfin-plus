// Moonfin+: a small note in the top corner that goes away by itself, for things said while something plays. A snack bar
// lies across the bottom of the picture, over the subtitles, for as long as the work takes.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

class PlusQuietNote {
  PlusQuietNote._();

  static OverlayEntry? _entry;
  static Timer? _timer;

  /// Shows [text] for [time], in place of the note before it. Never takes the focus or a press.
  static void show(OverlayState? overlay, String text, {IconData? icon, Duration time = const Duration(milliseconds: 1800)}) {
    hide();
    if (overlay == null || !overlay.mounted) return;
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        top: 28,
        right: 36,
        child: IgnorePointer(
          child: ExcludeFocus(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 200),
              builder: (_, t, child) => Opacity(opacity: t, child: child),
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xB3101218), borderRadius: AppRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                    if (icon != null) Icon(icon, size: 16, color: Colors.white70),
                    Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    _timer = Timer(time, hide);
  }

  static void hide() {
    _timer?.cancel();
    _timer = null;
    final entry = _entry;
    _entry = null;
    if (entry != null && entry.mounted) entry.remove();
    entry?.dispose();
  }
}
