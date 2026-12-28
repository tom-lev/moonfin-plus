// Moonfin+: the Live TV guide as a "what's on now" board, in place of the official timeline grid on TV and desktop.
//
// One row per channel: its logo, what's on now (title, season/episode and episode title, a progress bar in the
// channel's color, time left), then what's next and what's after it. Above the board, the focused channel's program
// with its artwork. Everything refreshes on every minute, so the bars move and a finished program hands over to the
// next one without a key press.
//
// The official grid is untouched: setting [plusGuideBoardEnabled] to false brings it back (git tag
// plus-guide-classic marks the code before the board).

import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../data/viewmodels/live_tv_guide_view_model.dart';
import '../l10n/app_localizations.dart';
import '../ui/screens/livetv/epg/epg_genre.dart';
import '../ui/widgets/bounded_network_image.dart';
import '../util/focus/dpad_keys.dart';
import 'channel_warmer.dart';
import 'text_sizes.dart';

/// Whether the landscape guide is the board. False brings back the official timeline grid.
const bool plusGuideBoardEnabled = true;

/// How much of the guide the board loads: the timeline's own window can be as short as 2.5 hours, which left the Later
/// column empty on channels that play movies.
Duration plusGuideWindow(Duration window) =>
    plusGuideBoardEnabled && window < const Duration(hours: 5) ? const Duration(hours: 5) : window;

class PlusGuideBoard extends StatefulWidget {
  const PlusGuideBoard({
    super.key,
    required this.vm,
    required this.onWatch,
    required this.formatTime,
    this.initialChannelId,
  });

  final LiveTvGuideViewModel vm;

  /// Opens the channel, the same way OK on the official grid does.
  final void Function(String channelId) onWatch;

  /// The clock format the user chose (12/24 h).
  final String Function(DateTime time) formatTime;

  /// The channel focus starts on (the last one watched), else the first.
  final String? initialChannelId;

  @override
  State<PlusGuideBoard> createState() => _PlusGuideBoardState();
}

// The design is drawn for a 1500 px wide board and scaled to the space it gets.
const double _designWidth = 1500;

/// How much larger than the design text is drawn, from the server (PlusTextSizes.guideBoard, 1.4 unless changed).
double get _tb => PlusTextSizes.instance.guideBoard;

/// One kind of text's own size, from the server: guideTitle (the big program name on top), guideOverview (its
/// description), guideChannels (channel names), guidePrograms (program names in the list). Not multiplied by [_tb].
double _tz(String key) => PlusTextSizes.instance.size(key);
const _bg = Color(0xFF05060A);
const _muted = Color(0xFF6E7790);
const _soft = Color(0xFFC3C9D8);
const _rec = Color(0xFFFF5A6A);

class _PlusGuideBoardState extends State<PlusGuideBoard> {
  final Map<int, FocusNode> _nodes = {};
  final Map<int, GlobalKey> _rowKeys = {};
  final _scroll = ScrollController();
  int _focused = 0;
  bool _placedInitialFocus = false;
  Timer? _minuteTimer;
  Timer? _settleTimer;
  String? _settlingId;
  final _warmer = PlusChannelWarmer();

  /// A program's title logo by its name, found in the library (Tunarr channels play the library): the logo's
  /// address, or null when the library has no such title or it has no logo. Absent while being looked up.
  static final Map<String, String?> _titleLogos = {};
  static final Set<String> _titleLogoAsked = {};

  LiveTvGuideViewModel get _vm => widget.vm;

  @override
  void initState() {
    super.initState();
    _vm.addListener(_onVm);
    PlusTextSizes.instance
      ..ensureStarted()
      ..addListener(_onVm);
    _scheduleMinuteTick();
  }

  @override
  void dispose() {
    _vm.removeListener(_onVm);
    PlusTextSizes.instance.removeListener(_onVm);
    _minuteTimer?.cancel();
    _settleTimer?.cancel();
    _warmer.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _onVm() {
    if (mounted) setState(() {});
  }

  /// Rebuild right after every minute turns, so progress, time left and the now/next hand-over stay current.
  void _scheduleMinuteTick() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    _minuteTimer = Timer(next.difference(now) + const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() {});
      _scheduleMinuteTick();
    });
  }

  FocusNode _node(int i) => _nodes.putIfAbsent(i, () => FocusNode(debugLabel: 'PlusGuideRow$i'));
  GlobalKey _rowKey(int i) => _rowKeys.putIfAbsent(i, GlobalKey.new);

  /// Every row's height including its gap, so a row's place in the list is known before it is ever drawn.
  double _rowExtent = 87;

  /// Moves the selection to row [i]. The list is scrolled first, by arithmetic (rows have a fixed height), so the
  /// row exists by the time it takes focus; a held key scrolls instantly instead of queueing animations. Keys always
  /// move from the selected row ([_focused]), so presses that arrive faster than the screen still all count.
  void _focusRow(int i, int count, {bool fast = false}) {
    if (count == 0) return;
    final target = i.clamp(0, count - 1);
    if (target != _focused) setState(() => _focused = target);
    if (_scroll.hasClients) {
      final pos = _scroll.position;
      final want = (target * _rowExtent - (pos.viewportDimension - _rowExtent) / 2)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((want - pos.pixels).abs() > 1) {
        if (fast) {
          _scroll.jumpTo(want);
        } else {
          unawaited(_scroll.animateTo(want, duration: const Duration(milliseconds: 140), curve: Curves.easeOutCubic));
        }
      }
    }
    final node = _node(target);
    if (node.context != null) {
      node.requestFocus();
    } else {
      // Not drawn yet: it will be on the next frame, now that the list has moved to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused == target) _node(target).requestFocus();
      });
    }
  }

  void _maybeLoadMore(int index) {
    if (_vm.hasMorePrograms && index + 12 >= _vm.programsHighWater) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_vm.loadMorePrograms());
      });
    }
  }

  /// Now, next and the one after next for [channelId].
  ({GuideProgram? now, GuideProgram? next, GuideProgram? later}) _slots(String channelId, DateTime t) {
    final nn = _vm.nowNextForChannel(channelId);
    GuideProgram? later;
    final next = nn.next;
    if (next != null) {
      for (final p in _vm.programsForChannel(channelId)) {
        if (!p.startDate.isBefore(next.endDate) && (later == null || p.startDate.isBefore(later.startDate))) {
          later = p;
        }
      }
    }
    return (now: nn.now, next: next, later: later);
  }

  String _remaining(GuideProgram p, DateTime t, AppLocalizations l10n) {
    final mins = (p.endDate.difference(t).inSeconds / 60).ceil();
    if (mins <= 0) return l10n.guideMinutesLeft(0);
    if (mins < 60) return l10n.guideMinutesLeft(mins);
    final h = mins ~/ 60, m = mins % 60;
    return m == 0 ? l10n.guideHoursLeft(h) : l10n.guideHoursMinutesLeft(h, m);
  }

  /// "S2 · E5 · Episode title", "S2 · E5", "Episode title", a movie's year, or empty.
  static String _episodeLine(GuideProgram p) {
    final s = p.rawData['ParentIndexNumber'], e = p.rawData['IndexNumber'];
    final title = p.episodeTitle?.trim() ?? '';
    return [
      if (s != null && e != null) 'S$s · E$e',
      if (title.isNotEmpty && title != p.name.trim()) title,
      if (s == null && title.isEmpty && p.rawData['ProductionYear'] != null) '${p.rawData['ProductionYear']}',
    ].join(' · ');
  }

  String? _logoUrl(GuideChannel c) => c.imageTag == null
      ? null
      : _vm.imageApi.getPrimaryImageUrl(c.id, maxHeight: 192, tag: c.imageTag);

  /// Looks up the artwork and the logo of the focused program [p] once the focus rests on it. Passing over a row asks
  /// for nothing, and coming back to it asks again.
  void _lookUpWhenSettled(GuideProgram? p) {
    if (_settlingId == p?.id) return;
    _settlingId = p?.id;
    _settleTimer?.cancel();
    if (p == null) return;
    _settleTimer = Timer(const Duration(milliseconds: 250), () {
      _lookUpTitleLogo(p);
      if (p.artworkSource != null || _vm.hasArtworkResult(p.id)) return;
      unawaited(_vm.artworkSourceFor(p).then((_) {
        if (mounted) setState(() {});
      }).catchError((Object _) {}));
    });
  }

  /// The library logo of [p]'s show or movie, once [_lookUpTitleLogo] found it.
  String? _titleLogoUrl(GuideProgram p) => _titleLogos[p.name.trim()];

  void _lookUpTitleLogo(GuideProgram p) {
    final name = p.name.trim();
    if (name.isEmpty || _titleLogos.containsKey(name)) return;
    if (_titleLogoAsked.add(name) && GetIt.instance.isRegistered<MediaServerClient>()) {
      final client = GetIt.instance<MediaServerClient>();
      unawaited(() async {
        String? url;
        try {
          final res = await client.itemsApi.getItems(
            searchTerm: name,
            includeItemTypes: const ['Series', 'Movie'],
            recursive: true,
            limit: 6,
            enableImageTypes: 'Logo',
          );
          final want = name.toLowerCase();
          for (final it in (res['Items'] as List? ?? const []).whereType<Map>()) {
            final tag = (it['ImageTags'] as Map?)?['Logo'];
            if ((it['Name'] as String? ?? '').trim().toLowerCase() == want && tag is String) {
              url = client.imageApi.getLogoImageUrl(it['Id'] as String, maxWidth: 800, tag: tag);
              break;
            }
          }
        } catch (_) {
          _titleLogoAsked.remove(name); // try again next time
          return;
        }
        _titleLogos[name] = url;
        if (mounted && url != null) setState(() {});
      }());
    }
  }

  String? _artworkUrl(GuideProgram p) {
    final art = p.artworkSource ?? _vm.cachedArtworkFor(p.id);
    if (art == null) return null;
    return art.isThumb
        ? _vm.imageApi.getThumbImageUrl(art.itemId, maxWidth: 1280, tag: art.tag)
        : _vm.imageApi.getPrimaryImageUrl(art.itemId, maxWidth: 1280, tag: art.tag);
  }

  Color _accentFor(GuideChannel c, GuideProgram? now) {
    final url = _logoUrl(c);
    final fallback = now == null ? const Color(0xFF8C95AD) : _genreColor(now);
    if (url == null) return fallback;
    final cached = _LogoAccent.cached(url);
    if (cached != null) return cached;
    _LogoAccent.resolve(url).then((_) {
      if (mounted) setState(() {});
    });
    return fallback;
  }

  /// Until the logo's color is known (or with no logo): the program's genre color, lifted to read on the board.
  static Color _genreColor(GuideProgram p) {
    final g = epgGenreFor(p);
    if (g.label.isEmpty) return const Color(0xFF8C95AD);
    final hsl = HSLColor.fromColor(g.color);
    return hsl.withLightness(hsl.lightness.clamp(.55, .65)).withSaturation(hsl.saturation.clamp(.45, .8)).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_vm.state == GuideState.loading && _vm.filteredChannels.isEmpty) {
      return const ColoredBox(color: _bg, child: Center(child: CircularProgressIndicator()));
    }
    final channels = _vm.filteredChannels;
    if (channels.isEmpty) {
      return ColoredBox(
        color: _bg,
        child: Center(child: Text(l10n.noProgramData, style: const TextStyle(color: _soft, fontSize: 18))),
      );
    }
    if (!_placedInitialFocus) {
      _placedInitialFocus = true;
      final start = channels.indexWhere((c) => c.id == widget.initialChannelId);
      _focused = start < 0 ? 0 : start;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusRow(_focused, _vm.filteredChannels.length);
      });
    }
    if (_focused >= channels.length) _focused = channels.length - 1;
    final t = DateTime.now();

    return ColoredBox(
      color: _bg,
      child: LayoutBuilder(builder: (context, box) {
        final s = (box.maxWidth / _designWidth).clamp(0.55, 1.4);
        final focusedChannel = channels[_focused];
        if (plusChannelWarmerEnabled) {
          _warmer.stand(focusedChannel, visible: () => mounted && (ModalRoute.of(this.context)?.isCurrent ?? true));
        }
        final focusedSlots = _slots(focusedChannel.id, t);
        _lookUpWhenSettled(focusedSlots.now);
        return Stack(children: [
          // The focused program's artwork, top right, fading into the board.
          Positioned(
            right: 0,
            top: 0,
            width: box.maxWidth * 0.68,
            height: 360 * s,
            child: _HeroArt(
              url: focusedSlots.now == null ? null : _artworkUrl(focusedSlots.now!),
              accent: _accentFor(focusedChannel, focusedSlots.now),
            ),
          ),
          Positioned(
            right: 28 * s,
            top: 18 * s,
            child: Text(widget.formatTime(t),
                style: TextStyle(color: Colors.white, fontSize: 24 * s * _tb, fontWeight: FontWeight.w300,
                    shadows: const [Shadow(blurRadius: 10, color: Colors.black54)])),
          ),
          Positioned(
            left: 20 * s,
            top: 22 * s,
            width: box.maxWidth * 0.62,
            child: _hero(focusedChannel, focusedSlots.now, t, s, l10n),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 330 * s,
            bottom: 8 * s,
            child: _board(channels, t, s, l10n),
          ),
        ]);
      }),
    );
  }

  Widget _titleOrLogo(String? logo, Widget text, {required double height, required double maxWidth}) {
    if (logo == null) return text;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: height),
        child: CachedNetworkImage(
          imageUrl: logo,
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          placeholder: (_, _) => text,
          errorWidget: (_, _, _) => text,
        ),
      ),
    );
  }

  Widget _hero(GuideChannel c, GuideProgram? p, DateTime t, double s, AppLocalizations l10n) {
    final logo = _logoUrl(c);
    final accent = _accentFor(c, p);
    final genre = p == null ? '' : epgGenreFor(p).label;
    final episode = p == null ? '' : _episodeLine(p);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Logo(url: logo, name: c.name, size: 112 * s, radius: 22 * s),
      SizedBox(width: 26 * s),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('${c.number != null ? '${c.number} · ' : ''}${c.name.toUpperCase()}',
                style: TextStyle(color: const Color(0xFFB9C1D6), fontSize: 15 * s * _tz('guideChannels'), fontWeight: FontWeight.w600,
                    letterSpacing: .4)),
            if (p != null) ...[
              SizedBox(width: 12 * s),
              Container(width: 8 * s, height: 8 * s, decoration: const BoxDecoration(color: _rec, shape: BoxShape.circle)),
              SizedBox(width: 6 * s),
              Text(l10n.liveBadge,
                  style: TextStyle(color: _rec, fontSize: 12 * s * _tb, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
            ],
          ]),
          SizedBox(height: 8 * s),
          // Moonfin+: the show's or movie's logo from the library in place of its name, when it has one.
          _titleOrLogo(
            p == null ? null : _titleLogoUrl(p),
            Text(p?.name ?? l10n.noProgramData,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: 40 * s * _tz('guideTitle'), fontWeight: FontWeight.w800, letterSpacing: -.8,
                    height: 1.1)),
            height: 40 * s * _tz('guideTitle') * 1.3,
            maxWidth: 560 * s,
          ),
          if (p != null) ...[
            SizedBox(height: 8 * s),
            Row(children: [
              if (episode.isNotEmpty)
                Flexible(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 9 * s, vertical: 3 * s),
                    decoration: BoxDecoration(color: Colors.white.withAlpha(26), borderRadius: BorderRadius.circular(6 * s)),
                    child: Text(episode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 13.5 * s * _tb, fontWeight: FontWeight.w700)),
                  ),
                ),
              if (episode.isNotEmpty) SizedBox(width: 10 * s),
              Text([if (genre.isNotEmpty) genre, '${widget.formatTime(p.startDate)} – ${widget.formatTime(p.endDate)}']
                  .join('  ·  '),
                  style: TextStyle(color: const Color(0xFFC9D0E2), fontSize: 16 * s * _tb)),
              if (p.hasTimer || p.hasSeriesTimer) ...[SizedBox(width: 10 * s), _RecBadge(s: s)],
            ]),
            if ((p.overview ?? '').isNotEmpty) ...[
              SizedBox(height: 10 * s),
              Text(p.overview!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: const Color(0xFFA3ABC0), fontSize: 15.5 * s * _tz('guideOverview'), height: 1.45)),
            ],
            SizedBox(height: 14 * s),
            Row(children: [
              SizedBox(width: 320 * s, child: _Bar(value: p.progressAt(t), color: accent, height: 4 * s)),
              SizedBox(width: 14 * s),
              Text(_remaining(p, t, l10n),
                  style: TextStyle(color: const Color(0xFFE6EAF4), fontSize: 15 * s * _tb, fontWeight: FontWeight.w600)),
            ]),
          ],
        ]),
      ),
    ]);
  }

  Widget _board(List<GuideChannel> channels, DateTime t, double s, AppLocalizations l10n) {
    final cols = _Cols(s);
    TextStyle head(Color c) => TextStyle(color: c, fontSize: 12 * s * _tb, fontWeight: FontWeight.w700, letterSpacing: 2.2);
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4 * s),
      padding: EdgeInsets.fromLTRB(18 * s, 14 * s, 18 * s, 6 * s),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24 * s),
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withAlpha(14), Colors.white.withAlpha(5)]),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      child: Column(children: [
        Container(
          padding: EdgeInsets.only(bottom: 12 * s, top: 4 * s),
          margin: EdgeInsets.only(bottom: 8 * s),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withAlpha(16)))),
          child: Row(children: [
            SizedBox(width: cols.channel, child: Padding(
              padding: EdgeInsets.only(left: 14 * s),
              child: Text('CHANNEL', style: head(_muted)),
            )),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: 22 * s),
                child: Row(children: [
                  Container(
                    width: 7 * s,
                    height: 7 * s,
                    decoration: BoxDecoration(color: _rec, shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: _rec.withAlpha(70), spreadRadius: 4 * s)]),
                  ),
                  SizedBox(width: 12 * s),
                  Text(l10n.onNow.toUpperCase(), style: head(Colors.white)),
                  SizedBox(width: 10 * s),
                  Text(widget.formatTime(t), style: head(const Color(0xFFFF8A96))),
                ]),
              ),
            ),
            SizedBox(width: cols.next, child: Padding(
              padding: EdgeInsets.only(left: 22 * s),
              child: Text(l10n.next.toUpperCase(), style: head(_muted)),
            )),
            SizedBox(width: cols.later, child: Padding(
              padding: EdgeInsets.only(left: 22 * s),
              child: Text('LATER', style: head(_muted)),
            )),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _rowExtent = 87 * s,
            padding: EdgeInsets.only(bottom: 6 * s),
            itemCount: channels.length,
            itemBuilder: (context, i) {
              _maybeLoadMore(i);
              return _row(channels, i, t, s, cols, l10n);
            },
          ),
        ),
      ]),
    );
  }

  Widget _row(List<GuideChannel> channels, int i, DateTime t, double s, _Cols cols, AppLocalizations l10n) {
    final c = channels[i];
    final slots = _slots(c.id, t);
    final now = slots.now;
    final accent = _accentFor(c, now);
    final focused = i == _focused;
    final remaining = now == null ? null : _remaining(now, t, l10n);
    final episode = now == null ? '' : _episodeLine(now);

    return Focus(
      key: _rowKey(i),
      focusNode: _node(i),
      onFocusChange: (has) {
        if (has && _focused != i) setState(() => _focused = i);
      },
      onKeyEvent: (_, event) {
        if (!event.isActionable) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key.isSelectKey) {
          widget.onWatch(channels[_focused.clamp(0, channels.length - 1)].id);
          return KeyEventResult.handled;
        }
        final fast = event is KeyRepeatEvent;
        if (key.isUpKey) {
          if (_focused > 0) _focusRow(_focused - 1, channels.length, fast: fast);
          return KeyEventResult.handled;
        }
        if (key.isDownKey) {
          _focusRow(_focused + 1, channels.length, fast: fast);
          return KeyEventResult.handled;
        }
        if (key.isLeftKey || key.isRightKey) return KeyEventResult.handled;
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _focusRow(i, channels.length);
          widget.onWatch(c.id);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 84 * s,
          margin: EdgeInsets.only(bottom: 3 * s),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16 * s),
            color: focused ? Colors.white.withAlpha(18) : Colors.transparent,
            border: Border.all(color: focused ? Colors.white.withAlpha(230) : Colors.transparent, width: 2 * s),
            boxShadow: focused ? [BoxShadow(color: Colors.black.withAlpha(180), blurRadius: 40 * s, offset: Offset(0, 16 * s))] : null,
          ),
          child: Row(children: [
            // Channel: logo, number and name.
            SizedBox(
              width: cols.channel,
              child: Row(children: [
                SizedBox(width: 8 * s),
                AnimatedScale(
                  scale: focused ? 1.08 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: _Logo(url: _logoUrl(c), name: c.name, size: 66 * s, radius: 14 * s, ring: focused),
                ),
                SizedBox(width: 14 * s),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (c.number != null)
                      Text('CH ${c.number}',
                          style: TextStyle(color: _muted, fontSize: 12 * s * _tz('guideChannels'), fontWeight: FontWeight.w700, letterSpacing: 1)),
                    Text(c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: focused ? Colors.white : const Color(0xFFD6DBE8),
                            fontSize: 15.5 * s * _tz('guideChannels'),
                            fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
            // On now: a tile tinted with the channel's color.
            Expanded(
              child: Container(
                height: 72 * s,
                margin: EdgeInsets.symmetric(horizontal: 6 * s),
                padding: EdgeInsets.symmetric(horizontal: 18 * s),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12 * s),
                  gradient: LinearGradient(colors: [
                    accent.withAlpha(focused ? 64 : 38),
                    Colors.white.withAlpha(5),
                  ], stops: const [0, .7]),
                ),
                child: now == null
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Text(l10n.noProgramData, style: TextStyle(color: _muted, fontSize: 15 * s * _tb)),
                      )
                    : Row(children: [
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(
                                    text: now.name,
                                    style: TextStyle(color: Colors.white, fontSize: 17.5 * s * _tz('guidePrograms'), fontWeight: FontWeight.w700)),
                                if (episode.isNotEmpty)
                                  TextSpan(
                                      text: '   $episode',
                                      style: TextStyle(color: const Color(0xFF8C95AD), fontSize: 13.5 * s * _tz('guidePrograms'))),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 8 * s),
                            _Bar(value: now.progressAt(t), color: accent, height: 3 * s),
                          ]),
                        ),
                        SizedBox(width: 18 * s),
                        SizedBox(
                          width: 130 * s,
                          child: _Remaining(text: remaining!, s: s),
                        ),
                      ]),
              ),
            ),
            SizedBox(width: cols.next, child: _Slot(p: slots.next, s: s, bright: true, formatTime: widget.formatTime)),
            SizedBox(width: cols.later, child: _Slot(p: slots.later, s: s, bright: false, formatTime: widget.formatTime)),
          ]),
        ),
      ),
    );
  }
}

class _Cols {
  _Cols(double s)
      : channel = 285 * s,
        next = 275 * s,
        later = 215 * s;
  final double channel, next, later;
}

/// "28m left" with the number large.
class _Remaining extends StatelessWidget {
  const _Remaining({required this.text, required this.s});
  final String text;
  final double s;

  @override
  Widget build(BuildContext context) {
    final m = RegExp(r'^(\d+)(.*)$').firstMatch(text);
    final small = TextStyle(color: const Color(0xFFAAB2C6), fontSize: 13 * s * _tb);
    return Text.rich(
      m == null
          ? TextSpan(text: text, style: small)
          : TextSpan(children: [
              TextSpan(text: m.group(1), style: TextStyle(color: Colors.white, fontSize: 17 * s * _tb, fontWeight: FontWeight.w700)),
              // A little air between the big number and its unit.
              WidgetSpan(child: SizedBox(width: 3 * s)),
              TextSpan(text: m.group(2), style: small),
            ]),
      textAlign: TextAlign.right,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// A next/later program: its start time over its name.
class _Slot extends StatelessWidget {
  const _Slot({required this.p, required this.s, required this.bright, required this.formatTime});
  final GuideProgram? p;
  final double s;
  final bool bright;
  final String Function(DateTime) formatTime;

  @override
  Widget build(BuildContext context) {
    final p = this.p;
    return Container(
      height: 64 * s,
      padding: EdgeInsets.symmetric(horizontal: 22 * s),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: Colors.white.withAlpha(18)))),
      child: p == null
          ? const SizedBox.shrink()
          : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min, children: [
              Text(formatTime(p.startDate),
                  style: TextStyle(color: _muted, fontSize: 12 * s * _tb, fontWeight: FontWeight.w600, letterSpacing: .4)),
              Row(children: [
                Flexible(
                  child: Text(p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: bright ? _soft : const Color(0xFF7D869D), fontSize: (bright ? 15 : 14.5) * s * _tz('guidePrograms'))),
                ),
                if (p.hasTimer || p.hasSeriesTimer) ...[SizedBox(width: 8 * s), _RecBadge(s: s)],
              ]),
            ]),
    );
  }
}

class _RecBadge extends StatelessWidget {
  const _RecBadge({required this.s});
  final double s;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 5 * s, vertical: 1 * s),
        decoration: BoxDecoration(border: Border.all(color: _rec, width: 1.5 * s), borderRadius: BorderRadius.circular(5 * s)),
        child: Text('REC', style: TextStyle(color: _rec, fontSize: 10 * s * _tb, fontWeight: FontWeight.w800, letterSpacing: .6)),
      );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color, required this.height});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: Colors.white.withAlpha(31))),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: color),
            ),
          ]),
        ),
      );
}

/// A channel logo in a rounded square, or the channel's initials when it has none.
class _Logo extends StatelessWidget {
  const _Logo({required this.url, required this.name, required this.size, required this.radius, this.ring = false});
  final String? url;
  final String name;
  final double size, radius;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join().toUpperCase();
    final fallback = ColoredBox(
      color: const Color(0xFF2A2F40),
      child: Center(
        child: Text(initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * .3)),
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(color: Colors.black.withAlpha(110), blurRadius: size * .25, offset: Offset(0, size * .07)),
        ],
        border: Border.all(color: ring ? Colors.white : Colors.white.withAlpha(30), width: ring ? 2 : 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: url == null
            ? fallback
            : BoundedNetworkImage(imageUrl: url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}

/// The focused program's artwork: a soft, blurred fill with the picture itself on top, both fading out to the left
/// and bottom into the page.
class _HeroArt extends StatelessWidget {
  const _HeroArt({required this.url, required this.accent});
  final String? url;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0x00000000), Color(0xCC000000), Color(0xFF000000)],
        stops: [0, .35, .7],
      ).createShader(r),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
          stops: [0, .45, 1],
        ).createShader(r),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: url == null
              ? DecoratedBox(
                  key: ValueKey(accent),
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(.4, -.3),
                      radius: 1.1,
                      colors: [accent.withAlpha(90), _bg.withAlpha(0)],
                    ),
                  ),
                  child: const SizedBox.expand(),
                )
              : Stack(key: ValueKey(url), fit: StackFit.expand, children: [
                  BoundedNetworkImage(imageUrl: url, fit: BoxFit.cover, blurSigma: 24, scale: .25, maxWidth: 480),
                  ColoredBox(color: _bg.withAlpha(60)),
                  // Fills the whole area (a poster or a square picture used to come out small): cropped at the
                  // edges, keeping its upper part, where faces usually are.
                  BoundedNetworkImage(imageUrl: url, fit: BoxFit.cover, alignment: const Alignment(0.3, -0.4),
                      fadeInDuration: const Duration(milliseconds: 250)),
                ]),
        ),
      ),
    );
  }
}

/// Each channel's color, read once from its logo: the most common vivid hue, brightened to read on the dark board.
/// A logo with no vivid color (black and white) gets a soft silver.
class _LogoAccent {
  static final Map<String, Color> _done = {};
  static final Map<String, Future<void>> _pending = {};

  static Color? cached(String url) => _done[url];

  static Future<void> resolve(String url) => _pending.putIfAbsent(url, () async {
        try {
          _done[url] = await _extract(url) ?? const Color(0xFFB4B9C6);
        } catch (_) {
          _done[url] = const Color(0xFFB4B9C6);
        }
      });

  static Future<Color?> _extract(String url) async {
    final provider = ResizeImage(CachedNetworkImageProvider(url), width: 24, height: 24);
    final stream = provider.resolve(ImageConfiguration.empty);
    final done = Completer<ui.Image>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
    }, onError: (e, _) {
      if (!done.isCompleted) done.completeError(e);
    });
    stream.addListener(listener);
    final ui.Image image;
    try {
      image = await done.future.timeout(const Duration(seconds: 15));
    } finally {
      stream.removeListener(listener);
    }
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    final bins = List.filled(12, 0.0);
    final sums = List.generate(12, (_) => [0.0, 0.0, 0.0]);
    for (var o = 0; o + 3 < data.lengthInBytes; o += 4) {
      final a = data.getUint8(o + 3);
      if (a < 128) continue;
      final color = Color.fromARGB(255, data.getUint8(o), data.getUint8(o + 1), data.getUint8(o + 2));
      final hsv = HSVColor.fromColor(color);
      if (hsv.saturation < .35 || hsv.value < .3) continue;
      final w = hsv.saturation * hsv.value;
      final b = (hsv.hue / 30).floor() % 12;
      bins[b] += w;
      sums[b][0] += color.r * w;
      sums[b][1] += color.g * w;
      sums[b][2] += color.b * w;
    }
    var best = -1;
    for (var b = 0; b < 12; b++) {
      if (bins[b] > 0 && (best < 0 || bins[b] > bins[best])) best = b;
    }
    if (best < 0 || bins[best] < 1.5) return null;
    final w = bins[best];
    final avg = Color.from(alpha: 1, red: sums[best][0] / w, green: sums[best][1] / w, blue: sums[best][2] / w);
    final hsl = HSLColor.fromColor(avg);
    return hsl
        .withSaturation(hsl.saturation.clamp(.45, .85))
        .withLightness(hsl.lightness.clamp(.52, .66))
        .toColor();
  }
}
