// Moonfin+: the player's subtitle list shows Hebrew and English only, and one row for the rest. Some files carry more than
// forty subtitles (Friends, Seinfeld), and the wanted one was far down the list.

import 'package:flutter/material.dart' show Icons;

import '../util/platform_detection.dart';

/// False brings back the full list.
bool get plusShortSubtitlesEnabled => PlatformDetection.isTV;

const plusMoreLanguagesIcon = Icons.translate;

const _ours = {'heb', 'he', 'iw', 'eng', 'en'};

/// [streams] as they should be listed at first. The one that is on now stays whatever its language is. The list is left
/// whole when hiding wouldn't save much, or when there would be nothing left.
List<Map<String, dynamic>> plusShortSubtitles(List<Map<String, dynamic>> streams, {required int? current}) {
  bool ours(Map<String, dynamic> s) => _ours.contains('${s['Language'] ?? ''}'.toLowerCase().split('-').first);
  if (!streams.any(ours)) return streams;
  final short = [for (final s in streams) if (ours(s) || s['Index'] == current) s];
  return streams.length - short.length < 3 ? streams : short;
}

String plusMoreLanguagesLabel(int hidden) => 'More languages ($hidden)';

