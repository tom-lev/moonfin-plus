// Moonfin+: "Add to channel" in the long-press menu of a movie or a show: puts it on one of the home server's Tunarr
// channels. The server (plus-api, :8114) knows what every channel plays, so a channel that already has the title is
// marked instead of offered. The title comes on right after what the channel shows now, which isn't disturbed, and the
// nightly rebuild of the channels keeps it. A title added here can be taken off here.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../l10n/app_localizations.dart';
import '../ui/widgets/focus/context_action.dart';
import '../ui/widgets/focusable_dialog_row.dart';
import '../ui/widgets/overlay_sheet.dart';
import 'error_log.dart';
import 'text_sizes.dart' show plusServerHost;

/// The menu's action for [item], or null when it can't be on a channel. An episode or a season stands for its show.
ItemContextAction? plusAddToChannelAction(BuildContext context, AggregatedItem item) {
  const types = {'Movie', 'Series', 'Season', 'Episode'};
  if (!types.contains(item.type) || item.serverId == 'seerr' || plusServerHost() == null) return null;
  final ofShow = item.type == 'Season' || item.type == 'Episode';
  return ItemContextAction(
    icon: Icons.live_tv,
    label: ofShow ? 'Add show to channel' : 'Add to channel',
    onSelect: () async {
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final message = await showFocusRestoringDialog<String>(
        context: context,
        builder: (_) => _ChannelDialog(itemId: item.id),
      );
      if (message != null) {
        messenger?.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 5)));
      }
    },
  );
}

class _ServerError implements Exception {
  const _ServerError(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<Map<String, dynamic>> _call(String path, {Map<String, String>? query, Map<String, Object?>? body}) async {
  final host = plusServerHost();
  final token = GetIt.instance<MediaServerClient>().accessToken;
  if (host == null || token == null) throw const _ServerError('Not signed in');
  final uri = Uri.http('$host:8114', path, query);
  final headers = {'Content-Type': 'application/json', 'X-Emby-Token': token};
  // The first add after the server started may wait for it to read the library.
  final res = await (body == null
          ? http.get(uri, headers: headers)
          : http.post(uri, headers: headers, body: jsonEncode(body)))
      .timeout(const Duration(seconds: 60));
  final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  if (res.statusCode != 200) throw _ServerError(data['error'] as String? ?? 'Server error ${res.statusCode}');
  return data;
}

typedef _Channel = ({int number, String name, String state});

class _ChannelDialog extends StatefulWidget {
  const _ChannelDialog({required this.itemId});
  final String itemId;

  @override
  State<_ChannelDialog> createState() => _ChannelDialogState();
}

class _ChannelDialogState extends State<_ChannelDialog> {
  List<_Channel>? _channels;
  String? _name;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await _call('/channels', query: {'item': widget.itemId});
      if (!mounted) return;
      setState(() {
        _name = (data['item'] as Map)['name'] as String?;
        _channels = [
          for (final c in (data['channels'] as List).cast<Map>())
            (number: c['number'] as int, name: c['name'] as String, state: c['state'] as String),
        ];
      });
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object e) {
    if (e is! _ServerError) plusLog('channels', e);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = e is _ServerError ? e.message : 'The channels server did not answer';
    });
  }

  Future<void> _pick(_Channel c) async {
    if (_busy || c.state == 'in') return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await _call(c.state == 'added' ? '/channels/remove' : '/channels/add',
          body: {'itemId': widget.itemId, 'channel': c.number});
      if (mounted) Navigator.pop(context, data['message'] as String? ?? 'Done');
    } catch (e) {
      _failed(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channels;
    final text = AppColorScheme.onSurface;
    Widget line() => Container(height: 1, color: text.withValues(alpha: 0.08));
    // The remote starts on the first channel that can take it.
    final first = channels?.indexWhere((c) => c.state == 'no') ?? -1;
    return Dialog(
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
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text('Add to channel', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: text)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(_error ?? _name ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: _error != null ? Colors.redAccent : text.withValues(alpha: 0.6))),
          ),
          line(),
          const SizedBox(height: 8),
          if (_busy || (channels == null && _error == null))
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: AppColorScheme.accent, strokeWidth: 2)),
            ),
          // Kept while busy, so the remote's focus has where to stay.
          if (channels != null)
            Flexible(
              child: Opacity(
                opacity: _busy ? 0.4 : 1,
                child: SingleChildScrollView(
                  child: Column(children: [
                    for (final (i, c) in channels.indexed)
                      FocusableDialogRow(
                        key: ValueKey(c.number),
                        icon: switch (c.state) {
                          'in' => Icons.check,
                          'added' => Icons.remove_circle_outline,
                          _ => Icons.add,
                        },
                        label: switch (c.state) {
                          'in' => '${c.number}  ${c.name}  ·  already on',
                          'added' => '${c.number}  ${c.name}  ·  take off',
                          _ => '${c.number}  ${c.name}',
                        },
                        dimmed: c.state == 'in',
                        autofocus: i == (first < 0 ? 0 : first),
                        onTap: () => _pick(c),
                      ),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 4),
          line(),
          const SizedBox(height: 4),
          FocusableDialogRow(
            label: AppLocalizations.of(context).cancel,
            onTap: () => Navigator.pop(context),
            dimmed: true,
          ),
        ]),
      ),
    );
  }
}
