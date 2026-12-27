// Moonfin+: what shows while a channel starts (it can take several seconds), in place of a bare spinner on black: the
// program's picture over the whole screen, the channel, the program's logo and how long is left of it, and one clear
// sign that it's loading: a moving line along the bottom edge and a wheel with words. Fades into the picture.
//
// The picture and logo come from the library by the program's name, like the guide board's (Tunarr channels play the
// library). A program that isn't there gets the channel's own logo, large.

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../data/viewmodels/live_tv_guide_view_model.dart';
import '../util/platform_detection.dart';
import 'error_log.dart';

/// False brings back the plain spinner.
bool get plusChannelTuningEnabled => PlatformDetection.isTV;

typedef _Art = ({String? logo, String? backdrop});

class PlusChannelTuning extends StatefulWidget {
  const PlusChannelTuning({super.key, required this.channel, required this.program});

  final GuideChannel channel;

  /// What's on, once the guide answered.
  final GuideProgram? program;

  @override
  State<PlusChannelTuning> createState() => _PlusChannelTuningState();
}

class _PlusChannelTuningState extends State<PlusChannelTuning> with SingleTickerProviderStateMixin {
  static final Map<String, _Art> _found = {};
  static final Map<String, Future<void>> _asked = {};

  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 350))..forward();

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  @override
  void didUpdateWidget(PlusChannelTuning old) {
    super.didUpdateWidget(old);
    if (old.program?.name != widget.program?.name) _lookUp();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  MediaServerClient get _client => GetIt.instance<MediaServerClient>();

  void _lookUp() {
    final name = widget.program?.name.trim() ?? '';
    if (name.isEmpty || _found.containsKey(name)) return;
    unawaited((_asked[name] ??= _read(name)).then((_) {
      if (mounted) setState(() {});
    }));
  }

  Future<void> _read(String name) async {
    try {
      final res = await _client.itemsApi.getItems(
        searchTerm: name,
        includeItemTypes: const ['Series', 'Movie'],
        recursive: true,
        limit: 6,
        enableImageTypes: 'Logo,Backdrop',
      );
      _Art art = (logo: null, backdrop: null);
      for (final it in (res['Items'] as List? ?? const []).whereType<Map>()) {
        if ((it['Name'] as String? ?? '').trim().toLowerCase() != name.toLowerCase()) continue;
        final id = it['Id'] as String;
        final logo = (it['ImageTags'] as Map?)?['Logo'];
        final backdrops = it['BackdropImageTags'];
        art = (
          logo: logo is String ? _client.imageApi.getLogoImageUrl(id, maxWidth: 800, tag: logo) : null,
          backdrop: backdrops is List && backdrops.isNotEmpty
              ? _client.imageApi.getBackdropImageUrl(id, maxWidth: 1920, tag: '${backdrops.first}')
              : null,
        );
        break;
      }
      _found[name] = art;
    } catch (e) {
      plusLog('channel screen', e);
      unawaited(Future(() => _asked.remove(name))); // next time asks again
    }
  }

  static String _left(GuideProgram p) {
    final m = p.endDate.difference(DateTime.now()).inMinutes + 1;
    if (m <= 1) return 'ending now';
    return m < 60 ? '$m min left' : '${m ~/ 60}h ${m % 60}m left';
  }

  static String _episode(GuideProgram p) {
    final s = p.rawData['ParentIndexNumber'], e = p.rawData['IndexNumber'];
    final title = p.episodeTitle?.trim() ?? '';
    return [
      if (s != null && e != null) 'S$s · E$e',
      if (title.isNotEmpty && title != p.name.trim()) title,
      if (s == null && title.isEmpty && p.rawData['ProductionYear'] != null) '${p.rawData['ProductionYear']}',
    ].join(' · ');
  }

  Widget _channelLogo(double size) {
    final c = widget.channel;
    final empty = Container(
      color: const Color(0xFF2A2F40),
      alignment: Alignment.center,
      child: Text(c.number ?? '', style: TextStyle(color: Colors.white, fontSize: size * .35, fontWeight: FontWeight.w700)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .2),
      child: SizedBox.square(
        dimension: size,
        child: c.imageTag == null
            ? empty
            : CachedNetworkImage(
                imageUrl: _client.imageApi.getPrimaryImageUrl(c.id, maxHeight: 384, tag: c.imageTag),
                fit: BoxFit.cover,
                placeholder: (_, _) => empty,
                errorWidget: (_, _, _) => empty,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.program;
    final c = widget.channel;
    final art = p == null ? null : _found[p.name.trim()];
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, box) {
        final s = box.maxWidth / 1280; // drawn for 1280 wide
        TextStyle text(double size, {Color color = Colors.white, FontWeight weight = FontWeight.w600}) =>
            TextStyle(color: color, fontSize: size * s, fontWeight: weight, height: 1.25);
        final name = Text(p?.name ?? c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: text(46, weight: FontWeight.w800));
        final episode = p == null ? '' : _episode(p);
        return ColoredBox(
          color: const Color(0xFF05060A),
          child: Stack(fit: StackFit.expand, children: [
            if (art?.backdrop case final url?)
              CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, fadeInDuration: const Duration(milliseconds: 300))
            else if (p != null && art != null)
              Align(alignment: const Alignment(0, -.35), child: _channelLogo(230 * s)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xF205060A), Color(0x9905060A), Color(0x3305060A)],
                  stops: [.06, .42, .8],
                ),
              ),
            ),
            Positioned(
              left: 60 * s,
              bottom: 58 * s,
              width: 800 * s,
              child: AnimatedBuilder(
                animation: _in,
                builder: (_, child) {
                  final t = Curves.easeOutCubic.transform(_in.value);
                  return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 24 * s * (1 - t)), child: child));
                },
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    _channelLogo(64 * s),
                    SizedBox(width: 16 * s),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (c.number != null) Text('CH ${c.number}', style: text(18, color: const Color(0xFFC3C9D8))),
                      Text(c.name, style: text(23)),
                    ]),
                  ]),
                  SizedBox(height: 22 * s),
                  if (art?.logo case final logo?)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 440 * s, maxHeight: 120 * s),
                      child: CachedNetworkImage(
                        imageUrl: logo,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        placeholder: (_, _) => name,
                        errorWidget: (_, _, _) => name,
                      ),
                    )
                  else if (p != null)
                    name,
                  if (p != null) ...[
                    SizedBox(height: 14 * s),
                    Text([if (episode.isNotEmpty) episode, _left(p)].join('  ·  '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: text(22, color: const Color(0xFFDDE2EE), weight: FontWeight.w500)),
                  ],
                ]),
              ),
            ),
            Positioned(
              right: 60 * s,
              bottom: 58 * s,
              child: Row(children: [
                SizedBox.square(
                  dimension: 34 * s,
                  child: CircularProgressIndicator(strokeWidth: 4 * s, color: Colors.white, backgroundColor: Colors.white24),
                ),
                SizedBox(width: 16 * s),
                Text('Starting channel…', style: text(23)),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(minHeight: 7 * s, color: Colors.white, backgroundColor: Colors.white24),
            ),
          ]),
        );
      }),
    );
  }
}
