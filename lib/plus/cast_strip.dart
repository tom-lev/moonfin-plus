// Moonfin+: who is in it, as a wide strip along the bottom of the player in place of the small see-through window in the
// middle: large portraits, the name and the role, on a solid ground, with the scene still in view above. Only the cast
// (no directors or writers), in the order of the credits: the show's own cast, then the episode's guests. Left and Right
// move, OK shows who that is (person_panel.dart), Back closes. The size is on the home server's text page ('castStrip').

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../ui/widgets/bounded_network_image.dart';
import '../ui/widgets/overlay_sheet.dart';
import '../util/focus/dpad_keys.dart';
import '../util/platform_detection.dart';
import 'text_sizes.dart';

/// False brings the small window back.
bool get plusCastStripEnabled => PlatformDetection.isTV;

typedef PlusCastMember = ({String? id, String name, String role, String? image});

/// The cast out of the player's list of people: actors and guests, in the order given, each once. A role that only
/// repeats the name is dropped, and so is the "(Guest Star)" the app adds to it.
List<PlusCastMember> plusCastOf(
  List<Map<String, dynamic>> people, {
  required AppLocalizations l10n,
  required String? Function(String id, String tag) image,
}) {
  final guest = l10n.guestStarWithRole('\u0000').split('\u0000');
  final seen = <String>{};
  return [
    for (final p in people)
      if ((p['Type'] == 'Actor' || p['Type'] == 'GuestStar') && seen.add('${p['Id'] ?? p['Name']}'))
        () {
          final name = '${p['Name'] ?? ''}'.trim();
          var role = '${p['Role'] ?? ''}'.trim();
          if (guest.length == 2 &&
              role.length > guest[0].length + guest[1].length &&
              role.startsWith(guest[0]) &&
              role.endsWith(guest[1])) {
            role = role.substring(guest[0].length, role.length - guest[1].length).trim();
          }
          if (role == name || role == l10n.guestStar) role = '';
          final id = p['Id']?.toString(), tag = p['PrimaryImageTag'] as String?;
          return (id: id, name: name, role: role, image: id == null || tag == null || tag.isEmpty ? null : image(id, tag));
        }(),
  ];
}

Future<void> plusShowCastStrip(
  BuildContext context,
  List<PlusCastMember> cast, {
  required void Function(BuildContext routeContext, String personId) onOpen,
  void Function(String personId)? onChosen,
}) => showFocusRestoringDialog<void>(
  context: context,
  barrierColor: Colors.transparent,
  useSafeArea: false,
  builder: (context) => Align(
    alignment: Alignment.bottomCenter,
    child: PlusCastStrip(cast: cast, onOpen: (id) => onOpen(context, id), onChosen: onChosen),
  ),
);

/// One unit of the strip's drawing: it's drawn for a screen 540 high, and never takes more than three quarters of it.
double _unit(Size screen) => math.min(screen.height / 540 * PlusTextSizes.instance.size('castStrip'), screen.height * 0.75 / 256);

const _photoWidth = 142.0, _photoHeight = 174.0;

/// The faces in view when the strip opens. Fetched a while after a film starts, so the strip opens with them in place.
/// They go where the app keeps all its pictures, with its limits, and are the same ones the strip would fetch.
const plusCastAhead = 8;

Future<void> plusPreloadCast(BuildContext context, List<PlusCastMember> cast) async {
  final u = _unit(MediaQuery.sizeOf(context));
  for (final member in cast.take(plusCastAhead)) {
    if (!context.mounted) return;
    if (member.image == null) continue;
    await BoundedNetworkImage.precache(
      context,
      member.image!,
      layoutWidth: _photoWidth * u,
      layoutHeight: _photoHeight * u,
    );
  }
}

class PlusCastStrip extends StatefulWidget {
  const PlusCastStrip({super.key, required this.cast, required this.onOpen, this.onChosen});

  final List<PlusCastMember> cast;
  final void Function(String personId) onOpen;

  /// Told of the person the frame rests on for a moment, so what OK shows can be fetched before it's pressed.
  final void Function(String personId)? onChosen;

  @override
  State<PlusCastStrip> createState() => _PlusCastStripState();
}

class _PlusCastStripState extends State<PlusCastStrip> {
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'PlusCastStrip');
  int _at = 0;
  Timer? _rest;
  double _step = 1;

  @override
  void initState() {
    super.initState();
    PlusTextSizes.instance
      ..ensureStarted()
      ..addListener(_redraw);
    // A new route's first focusable is focused after autofocus, so it is asked for once more.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    _rested();
  }

  void _rested() {
    _rest?.cancel();
    final id = widget.cast[_at].id, tell = widget.onChosen;
    if (id != null && tell != null) _rest = Timer(const Duration(milliseconds: 250), () => tell(id));
  }

  @override
  void dispose() {
    PlusTextSizes.instance.removeListener(_redraw);
    _rest?.cancel();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (isActivateKey(event)) {
      final id = widget.cast[_at].id;
      if (id != null) widget.onOpen(id);
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowLeft && key != LogicalKeyboardKey.arrowRight) {
      // Up and Down have nowhere to go, and must not reach the player's buttons under the strip.
      return key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final to = (_at + (key == LogicalKeyboardKey.arrowRight ? 1 : -1)).clamp(0, widget.cast.length - 1);
    if (to != _at) {
      setState(() => _at = to);
      _rested();
      final pos = _scroll.position;
      // One face stays in view before the chosen one, so it's clear there are more on both sides.
      unawaited(_scroll.animateTo(
        ((to - 1) * _step).clamp(0.0, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      ));
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final u = _unit(screen);
    final photo = Size(_photoWidth * u, _photoHeight * u), width = 163 * u, gap = 9 * u;
    _step = width + gap;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: MediaQuery.withNoTextScaling(
        child: Material(
          color: const Color(0xFF0E1118),
          child: SizedBox(
            width: screen.width,
            height: 256 * u,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ListView.separated(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(24 * u, 16 * u, 24 * u, 0),
                itemCount: widget.cast.length,
                separatorBuilder: (_, _) => SizedBox(width: gap),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () {
                    final id = widget.cast[i].id;
                    if (id != null) widget.onOpen(id);
                  },
                  child: _Member(member: widget.cast[i], chosen: i == _at, width: width, photo: photo, u: u),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Member extends StatelessWidget {
  const _Member({required this.member, required this.chosen, required this.width, required this.photo, required this.u});

  final PlusCastMember member;
  final bool chosen;
  final double width;
  final Size photo;
  final double u;

  @override
  Widget build(BuildContext context) {
    final initials = member.name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.characters.first).join();
    final blank = Center(
      child: Text(initials, style: TextStyle(fontSize: 46 * u, fontWeight: FontWeight.w600, color: const Color(0xFF8B93A7))),
    );
    // A long name gets a little smaller before it's cut.
    Widget line(String text, double height, TextStyle style) => SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width * 1.45),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: Column(children: [
        // The frame is drawn around the photo and takes no room, so nothing moves when it changes places.
        CustomPaint(
          foregroundPainter: chosen ? _Frame(u) : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10 * u),
            child: ColoredBox(
              color: const Color(0xFF2A3040),
              child: SizedBox.fromSize(
                size: photo,
                child: member.image == null
                    ? blank
                    : BoundedNetworkImage(
                        imageUrl: member.image!,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.7),
                        errorBuilder: (_, _, _) => blank,
                      ),
              ),
            ),
          ),
        ),
        SizedBox(height: 7 * u),
        line(member.name, 24 * u, TextStyle(fontSize: 19 * u, fontWeight: FontWeight.w700, color: Colors.white)),
        line(member.role, 22 * u, TextStyle(fontSize: 16.5 * u, color: const Color(0xFFB9C0CF))),
      ]),
    );
  }
}

class _Frame extends CustomPainter {
  const _Frame(this.u);
  final double u;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius((Offset.zero & size).inflate(3.5 * u), Radius.circular(13 * u)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * u
      ..color = Colors.white,
  );

  @override
  bool shouldRepaint(_Frame old) => old.u != u;
}
