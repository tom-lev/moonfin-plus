// Moonfin+: choosing the exact seconds of a moment to send. The last two minutes lie as a strip of pictures with a
// handle at the start and one at the end; the big picture is the second the handle stands on, with what is said there,
// and the lines under the strip show when someone speaks. "Play it" plays just that part in the player itself.
// The pictures come from the home server (clips, :8115/chooser): a small one for every ten seconds at once, the exact
// ones in the background. Until one is there the nearest stands in; the cut is exact either way.
//
// Up switches between a video and a picture: then there is one handle, and what is seen is sent as it is, with its line.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/widgets/overlay_sheet.dart';
import '../util/focus/dpad_keys.dart';

/// The player, as far as playing a part of the film needs it. A channel has none: it can't be taken back and forth.
class PlusClipPlayer {
  const PlusClipPlayer({
    required this.isPlaying,
    required this.position,
    required this.positions,
    required this.pause,
    required this.resume,
    required this.seek,
  });

  final bool Function() isPlaying;
  final Duration Function() position;
  final Stream<Duration> positions;
  final Future<void> Function() pause, resume;
  final Future<void> Function(Duration to) seek;
}

/// What the server answers when a moment is opened. All in seconds of the file.
class PlusClipWindow {
  const PlusClipWindow({
    required this.id,
    required this.from,
    required this.to,
    required this.start,
    required this.end,
    this.step = 10,
    this.targets = const [],
  });

  factory PlusClipWindow.of(Map<String, dynamic> j) => PlusClipWindow(
    id: '${j['id']}',
    from: j['from'] as int,
    to: j['to'] as int,
    start: j['start'] as int,
    end: j['end'] as int,
    step: j['step'] as int? ?? 10,
    targets: [for (final t in (j['targets'] as List? ?? const []).whereType<Map>()) (id: '${t['id']}', name: '${t['name']}')],
  );

  final String id;
  final int from, to, start, end, step;
  final List<({String id, String name})> targets;
}

/// Which pictures are ready, and what is said when.
class PlusClipPictures {
  PlusClipPictures.of(Map<String, dynamic> j)
    : strip = {...(j['strip'] as List? ?? const []).whereType<int>()},
      exact = {...(j['have'] as List? ?? const []).whereType<int>()},
      done = j['done'] == true,
      lines = [
        for (final l in (j['lines'] as List? ?? const []).whereType<List>())
          if (l.length == 3) (from: (l[0] as num).toDouble(), to: (l[1] as num).toDouble(), text: '${l[2]}'),
      ];

  final Set<int> strip, exact;
  final bool done;
  final List<({double from, double to, String text})> lines;
}

/// A picture has the same start and end.
typedef PlusClipChoice = ({String id, int start, int end, String to, bool picture});

/// "WhatsApp to Tomer" is a long way to say who gets it.
String plusSendLabel(String target) => target.contains(' to ') ? 'Send to ${target.split(' to ').last}' : 'Send: $target';

String plusClipTime(int s) {
  final two = (s % 60).toString().padLeft(2, '0'), m = s ~/ 60;
  return m < 60 ? '$m:$two' : '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:$two';
}

/// Null after Back. The film stands still meanwhile and is afterwards where it was.
Future<PlusClipChoice?> plusChooseClip(
  BuildContext context, {
  required PlusClipWindow window,
  required Future<PlusClipPictures> Function() pictures,
  required ImageProvider Function(String kind, int n) image,
  PlusClipPlayer? player,
}) async {
  final played = player?.isPlaying() ?? false, at = player?.position();
  if (played) await player!.pause();
  if (!context.mounted) return null;
  var moved = false;
  try {
    return await showFocusRestoringDialog<PlusClipChoice>(
      context: context,
      barrierColor: Colors.transparent,
      useSafeArea: false,
      builder: (_) => PlusClipChooser(window: window, pictures: pictures, image: image, player: player, onMoved: () => moved = true),
    );
  } finally {
    if (moved) await player!.seek(at!);
    if (played) await player!.resume();
  }
}

class PlusClipChooser extends StatefulWidget {
  const PlusClipChooser({super.key, required this.window, required this.pictures, required this.image, required this.player, required this.onMoved});

  final PlusClipWindow window;
  final Future<PlusClipPictures> Function() pictures;
  final ImageProvider Function(String kind, int n) image;
  final PlusClipPlayer? player;

  /// The film was taken to another place, so it has to go back.
  final VoidCallback onMoved;

  @override
  State<PlusClipChooser> createState() => _PlusClipChooserState();
}

class _PlusClipChooserState extends State<PlusClipChooser> {
  static const _amber = Color(0xFFFFB01F), _ground = Color(0xFF0B0D12), _shortest = 1;
  final _focus = FocusNode(debugLabel: 'PlusClipChooser');
  final _used = <ImageProvider>{};
  late int _start = widget.window.start, _end = widget.window.end;
  PlusClipPictures _got = PlusClipPictures.of(const {});
  Timer? _ask;
  int _held = 0;
  bool _atEnd = false; // which handle moves
  bool _asPicture = false;
  late int _still = widget.window.end; // the second of the picture: where the film was stopped
  int? _button; // the row under the strip, or null on the strip
  StreamSubscription<Duration>? _playing;
  double? _head; // where "Play it" is, in seconds; null when it doesn't play
  bool _arrived = false;

  int get _at => _asPicture
      ? _still
      : _atEnd
      ? _end
      : _start;
  int get _span => widget.window.to - widget.window.from;

  List<({IconData icon, String label, VoidCallback run})> get _buttons => [
    if (_hasPlay) (icon: Icons.play_arrow_rounded, label: 'Play it', run: _play),
    for (final t in widget.window.targets)
      (
        icon: Icons.send_rounded,
        label: plusSendLabel(t.name),
        run: () =>
            Navigator.of(context)
                .pop((id: widget.window.id, start: _asPicture ? _still : _start, end: _asPicture ? _still : _end, to: t.id, picture: _asPicture)),
      ),
  ];

  bool get _hasPlay => widget.player != null && !_asPicture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    unawaited(_look());
  }

  @override
  void dispose() {
    _ask?.cancel();
    unawaited(_playing?.cancel());
    _focus.dispose();
    // Two minutes of pictures would push the app's own out of its memory.
    for (final i in _used) {
      unawaited(i.evict());
    }
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final got = await widget.pictures();
      if (!mounted) return;
      setState(() => _got = got);
      if (got.done) return;
    } catch (_) {
      // Asked again; the handles work without pictures too.
      if (!mounted) return;
    }
    _ask = Timer(const Duration(milliseconds: 700), () => unawaited(_look()));
  }

  ImageProvider _picture(String kind, int n) {
    final i = widget.image(kind, n);
    _used.add(i);
    return i;
  }

  /// The exact picture of a second, else the nearest one there is.
  ImageProvider? _pictureAt(int second) {
    if (_got.exact.contains(second)) return _picture('frame', second);
    final small = (second - widget.window.from) ~/ widget.window.step;
    if (_got.exact.isNotEmpty) {
      final near = _got.exact.reduce((a, b) => (a - second).abs() <= (b - second).abs() ? a : b);
      if ((near - second).abs() < widget.window.step / 2 || _got.strip.isEmpty) return _picture('frame', near);
    }
    if (_got.strip.isEmpty) return null;
    return _picture('strip', _got.strip.reduce((a, b) => (a - small).abs() <= (b - small).abs() ? a : b));
  }

  void _move(int by) => setState(() {
    if (_asPicture) {
      _still = (_still + by).clamp(widget.window.from, widget.window.to);
    } else if (_atEnd) {
      _end = (_end + by).clamp(_start + _shortest, widget.window.to);
    } else {
      _start = (_start + by).clamp(widget.window.from, _end - _shortest);
    }
  });

  void _play() {
    final player = widget.player!;
    widget.onMoved();
    setState(() => _head = _start.toDouble());
    _arrived = false;
    unawaited(_playing?.cancel());
    _playing = player.positions.listen((p) {
      final s = p.inMilliseconds / 1000;
      // Until the player gets there it still tells the old place, which lies past the end.
      _arrived = _arrived || (s >= _start - 3 && s < math.min(_start + 3, _end));
      if (!_arrived || !mounted) return;
      if (s >= _end) return _stop();
      setState(() => _head = s);
    });
    unawaited(() async {
      await player.seek(Duration(seconds: _start));
      if (mounted && _head != null) await player.resume();
    }());
  }

  /// A moment after it stopped, so the same press of Back doesn't go on to close the page.
  bool _justStopped = false;

  void _stop() {
    if (_head == null) return;
    _justStopped = true;
    Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _justStopped = false);
    });
    unawaited(_playing?.cancel());
    _playing = null;
    unawaited(widget.player!.pause());
    if (mounted) setState(() => _head = null);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (_head != null) {
      // While it plays, OK and Back only stop it.
      if (event is KeyDownEvent && (isActivateKey(event) || key.isBackKey)) _stop();
      return KeyEventResult.handled;
    }
    if (key.isBackKey) return KeyEventResult.ignored;
    if (isActivateKey(event)) {
      if (_button == null) {
        if (!_asPicture) setState(() => _atEnd = !_atEnd);
      } else {
        _buttons[_button!].run();
      }
      return KeyEventResult.handled;
    }
    if (!key.isDirectional) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.handled;
    }
    if (key.isDownKey) {
      if (_button == null && _buttons.isNotEmpty) setState(() => _button = _hasPlay ? math.min(1, _buttons.length - 1) : 0);
    } else if (key.isUpKey) {
      if (event is KeyDownEvent) {
        setState(() => _button == null ? _asPicture = !_asPicture : _button = null);
      }
    } else {
      final way = key.isRightKey ? 1 : -1;
      if (_button != null) {
        if (event is KeyDownEvent) setState(() => _button = (_button! + way).clamp(0, _buttons.length - 1));
      } else {
        _held = event is KeyRepeatEvent ? _held + 1 : 0;
        _move(
          way *
              (_held > 14
                  ? 5
                  : _held > 5
                  ? 2
                  : 1),
        );
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context), u = math.min(screen.height / 1080, screen.width / 1920);
    final wide = screen.width - 160 * u, w = widget.window;
    double x(num second) => (second - w.from) / _span * wide;
    TextStyle style(double size, {Color color = Colors.white, FontWeight weight = FontWeight.w600}) =>
        TextStyle(fontSize: size * u, color: color, fontWeight: weight, height: 1.2);
    final playing = _head != null, big = playing ? null : _pictureAt(_at);
    // The second a clip ends on isn't in it any more, so the line said until then is the one that counts.
    final when = _atEnd && !_asPicture ? _end - .05 : _at + .05;
    final said = playing ? null : _got.lines.where((l) => l.from <= when && l.to > when).firstOrNull;
    final cells = (_span / w.step).ceil();

    Widget handle(bool end) {
      final on = (_asPicture || end == _atEnd) && _button == null && !playing;
      return Positioned(
        left:
            x(
              _asPicture
                  ? _still
                  : end
                  ? _end
                  : _start,
            ) -
            13 * u,
        top: -6 * u,
        bottom: -6 * u,
        width: 26 * u,
        child: DecoratedBox(
          decoration: BoxDecoration(color: on ? _amber : Colors.white, borderRadius: BorderRadius.circular(12 * u)),
          child: Center(
            child: Container(
              width: 6 * u,
              height: 44 * u,
              decoration: BoxDecoration(color: _ground, borderRadius: BorderRadius.circular(3 * u)),
            ),
          ),
        ),
      );
    }

    Widget label(bool end) {
      final on = (_asPicture || end == _atEnd) && _button == null && !playing;
      // Side by side when the two come close, and always inside the screen.
      final gap = 200 * u, a = x(_start), b = x(_end), push = math.max(0.0, gap - (b - a)) / 2;
      var middle = end ? b + push : a - push;
      if (a - push < gap / 2 - 70 * u) middle = end ? math.max(b, gap * 1.5 - 70 * u) : gap / 2 - 70 * u;
      if (b + push > wide - gap / 2 + 70 * u) middle = end ? wide - gap / 2 + 70 * u : math.min(a, wide - gap * 1.5 + 70 * u);
      if (_asPicture) middle = x(_still).clamp(40 * u, wide - 40 * u);
      return Positioned(
        left: middle - 150 * u,
        width: 300 * u,
        top: 0,
        child: Center(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 14 * u, vertical: 3 * u),
            decoration: BoxDecoration(color: on ? _amber : Colors.transparent, borderRadius: BorderRadius.circular(9 * u)),
            child: Text(
              _asPicture ? plusClipTime(_still) : '${end ? 'End' : 'Start'} ${plusClipTime(end ? _end : _start)}',
              maxLines: 1,
              style: style(26, color: on ? const Color(0xFF14161C) : const Color(0xFFDFE3EC)),
            ),
          ),
        ),
      );
    }

    Widget shade(double left, double width) => Positioned(
      left: left,
      width: math.max(width, 0),
      top: 0,
      bottom: 0,
      child: const ColoredBox(color: Color(0xBF0B0D12)),
    );

    // Android sends Back a second time, past the keys, as a wish to leave the page.
    return PopScope(
      canPop: !playing && !_justStopped,
      onPopInvokedWithResult: (left, _) {
        if (!left) _stop();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: MediaQuery.withNoTextScaling(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!playing)
                    ColoredBox(
                      color: Colors.black,
                      child: big == null
                          ? null
                          : Image(image: big, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x000B0D12), Color(0xE60B0D12), _ground],
                        stops: [.5, .68, .78],
                      ),
                    ),
                  ),
                  if (said != null)
                    Positioned(
                      left: 200 * u,
                      right: 200 * u,
                      bottom: 400 * u,
                      child: Text(
                        said.text,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        // Files whose full stop comes first are written for a left-to-right player.
                        textDirection: RegExp(r'^[^.,!?…-]*[֐-׿]').hasMatch(said.text) ? TextDirection.rtl : TextDirection.ltr,
                        style: style(40).copyWith(
                          shadows: [
                            Shadow(blurRadius: 6 * u),
                            Shadow(blurRadius: 3 * u, offset: Offset(0, 2 * u)),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    left: 80 * u,
                    width: wide,
                    bottom: 44 * u,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text('Save the moment', style: style(38, weight: FontWeight.w700)),
                            const Spacer(),
                            if (!_asPicture) ...[
                              Text('${_end - _start}', style: style(46, weight: FontWeight.w700)),
                              SizedBox(width: 10 * u),
                              Text(
                                _end - _start == 1 ? 'second' : 'seconds',
                                style: style(30, color: const Color(0xFFC9CEDB), weight: FontWeight.w400),
                              ),
                              SizedBox(width: 34 * u),
                            ],
                            GestureDetector(
                              onTap: () => setState(() {
                                _asPicture = !_asPicture;
                                _button = null;
                              }),
                              child: Container(
                                padding: EdgeInsets.all(5 * u),
                                decoration: BoxDecoration(color: const Color(0xFF262B37), borderRadius: BorderRadius.circular(34 * u)),
                                child: Row(
                                  children: [
                                    for (final (picture, icon, name) in const [
                                      (false, Icons.videocam_rounded, 'Video'),
                                      (true, Icons.image_rounded, 'Picture'),
                                    ])
                                      Container(
                                        padding: EdgeInsets.symmetric(horizontal: 24 * u, vertical: 8 * u),
                                        decoration: BoxDecoration(
                                          color: picture == _asPicture ? Colors.white : null,
                                          borderRadius: BorderRadius.circular(29 * u),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(icon, size: 28 * u, color: picture == _asPicture ? _ground : const Color(0xFFC9CEDB)),
                                            SizedBox(width: 10 * u),
                                            Text(name, style: style(26, color: picture == _asPicture ? _ground : const Color(0xFFC9CEDB))),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8 * u),
                        SizedBox(
                          height: 44 * u,
                          width: wide,
                          child: Stack(clipBehavior: Clip.none, children: [if (!_asPicture) label(false), label(true)]),
                        ),
                        SizedBox(height: 10 * u),
                        SizedBox(
                          height: 124 * u,
                          width: wide,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12 * u),
                                  child: Stack(
                                    children: [
                                      const Positioned.fill(child: ColoredBox(color: Color(0xFF1B1F29))),
                                      for (var n = 0; n < cells; n++)
                                        Positioned(
                                          left: x(w.from + n * w.step),
                                          width: wide / _span * w.step + 1,
                                          top: 0,
                                          bottom: 0,
                                          child: _cell(n) ?? const SizedBox.shrink(),
                                        ),
                                      if (!_asPicture) ...[shade(0, x(_start)), shade(x(_end), wide - x(_end))],
                                    ],
                                  ),
                                ),
                              ),
                              if (!_asPicture)
                                Positioned(
                                  left: x(_start) - 13 * u,
                                  width: x(_end) - x(_start) + 26 * u,
                                  top: -6 * u,
                                  bottom: -6 * u,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.white, width: 6 * u),
                                      borderRadius: BorderRadius.circular(14 * u),
                                    ),
                                  ),
                                ),
                              if (!_asPicture) handle(false),
                              handle(true),
                              if (playing)
                                Positioned(
                                  left: x(_head!.clamp(_start, _end)) - 3 * u,
                                  width: 6 * u,
                                  top: -14 * u,
                                  bottom: -14 * u,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(color: _amber, borderRadius: BorderRadius.circular(3 * u)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(height: 20 * u),
                        SizedBox(
                          height: 9 * u,
                          width: wide,
                          child: Stack(
                            children: [
                              for (final l in _got.lines)
                                if (l.to > w.from && l.from < w.to)
                                  Positioned(
                                    left: x(math.max(l.from, w.from)),
                                    width: math.max(x(math.min(l.to, w.to)) - x(math.max(l.from, w.from)) - 3 * u, 3 * u),
                                    top: 0,
                                    bottom: 0,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: (_asPicture ? l.from <= when && l.to > when : l.from < _end && l.to > _start)
                                            ? const Color(0xFF8FC7FF)
                                            : const Color(0xFF4A5162),
                                        borderRadius: BorderRadius.circular(5 * u),
                                      ),
                                    ),
                                  ),
                            ],
                          ),
                        ),
                        SizedBox(height: 30 * u),
                        Row(
                          children: [
                            for (final (i, b) in _buttons.indexed)
                              Padding(
                                padding: EdgeInsets.only(right: 18 * u),
                                child: GestureDetector(
                                  onTap: b.run,
                                  child: Container(
                                    padding: EdgeInsets.symmetric(horizontal: 28 * u, vertical: 15 * u),
                                    decoration: BoxDecoration(
                                      color: _button == i && !playing ? Colors.white : const Color(0xFF262B37),
                                      borderRadius: BorderRadius.circular(40 * u),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(b.icon, size: 30 * u, color: _button == i && !playing ? _ground : Colors.white),
                                        SizedBox(width: 12 * u),
                                        Text(b.label, style: style(27, color: _button == i && !playing ? _ground : Colors.white)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Text(
                                playing
                                    ? 'OK: stop'
                                    : _asPicture
                                    ? 'Left, Right: one second  ·  hold: faster  ·  Up: video'
                                    : 'OK: start / end  ·  hold: faster  ·  Up: picture',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: style(24, color: const Color(0xFF98A0B3), weight: FontWeight.w400),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget? _cell(int n) {
    final middle = widget.window.from + n * widget.window.step + widget.window.step ~/ 2;
    final near = [
      for (final s in _got.exact)
        if ((s - middle).abs() <= widget.window.step / 2) s,
    ];
    final image = _got.strip.contains(n)
        ? _picture('strip', n)
        : near.isEmpty
        ? null
        : _picture('frame', near.reduce((a, b) => (a - middle).abs() <= (b - middle).abs() ? a : b));
    return image == null ? null : Image(image: image, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink());
  }
}
