// Moonfin+: who an actor of the cast strip is, the way IMDb shows it: photo, age, a few lines about them, and what they
// are known for with IMDb's ratings and what is on the server. Opens over the strip while the film goes on; Left and
// Right walk the titles, OK opens one, Back returns to the strip. All of it comes from the home server (plus-api,
// GET :8114/person), asked for while an actor is only chosen in the strip, so a press finds it ready.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:server_core/server_core.dart';

import '../ui/widgets/bounded_network_image.dart';
import '../ui/widgets/overlay_sheet.dart';
import '../util/focus/dpad_keys.dart';
import 'cast_strip.dart' show PlusCastMember;
import 'error_log.dart';
import 'text_sizes.dart' show plusServerHost;

typedef PlusTitle = ({String title, String year, String role, double? rating, String? poster, String type, int tmdbId, String? itemId});

class PlusPerson {
  const PlusPerson({required this.name, this.job = '', this.photo, this.born = '', this.bio = '', this.titles = const []});

  final String name, job, born, bio;
  final String? photo;
  final List<PlusTitle> titles;

  factory PlusPerson.of(Map<String, dynamic> j) {
    String text(Object? v) => v is String ? v.trim() : '';
    return PlusPerson(
      name: text(j['name']),
      job: text(j['job']),
      photo: j['photo'] as String?,
      born: plusBornLines(text(j['born']), text(j['died']), j['age'] is int ? j['age'] as int : null, text(j['place'])),
      bio: text(j['bio']),
      titles: [
        for (final t in (j['titles'] as List? ?? const []).whereType<Map>())
          if (t['tmdbId'] is int)
            (
              title: text(t['title']),
              year: text(t['year']),
              role: text(t['role']),
              rating: (t['rating'] as num?)?.toDouble(),
              poster: t['poster'] as String?,
              type: text(t['type']),
              tmdbId: t['tmdbId'] as int,
              itemId: t['itemId'] as String?,
            ),
      ],
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _day(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

/// "Sep 16, 1971 (age 55)" and the place under it; for someone who died, both days and the age they reached.
String plusBornLines(String born, String died, int? age, String place) {
  final from = _day(born), to = _day(died);
  final years = age == null ? '' : ' (age $age)';
  return [
    if (from.isNotEmpty) to.isEmpty ? '$from$years' : from,
    if (to.isNotEmpty) 'Died $to$years',
    // The town and the country are enough: "Newton, Massachusetts, USA".
    if (place.isNotEmpty) place,
  ].join('\n');
}

final _people = <String, Future<PlusPerson?>>{};

/// Null when the server knows nothing or doesn't answer; then the next ask tries again.
Future<PlusPerson?> plusPerson(String id) => _people[id] ??= () async {
  PlusPerson? person;
  try {
    final host = plusServerHost();
    if (host != null) {
      final res = await http.get(
        Uri.http('$host:8114', '/person', {'item': id}),
        headers: {'X-Emby-Token': GetIt.instance<MediaServerClient>().accessToken ?? ''},
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw StateError('person: ${res.statusCode}');
      person = PlusPerson.of(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
    }
  } catch (e) {
    plusLog('person', e);
  }
  if (person == null) unawaited(_people.remove(id));
  return person;
}();

/// Opens over the strip; gives back the title that was chosen, or null after Back.
Future<PlusTitle?> plusShowPerson(
  BuildContext context,
  PlusCastMember member, {
  required String playing,
  Future<PlusPerson?> Function(String id) load = plusPerson,
}) => showFocusRestoringDialog<PlusTitle>(
  context: context,
  barrierColor: Colors.transparent,
  useSafeArea: false,
  builder: (_) => Align(
    alignment: Alignment.bottomCenter,
    child: PlusPersonPanel(member: member, playing: playing, person: load(member.id!)),
  ),
);

class PlusPersonPanel extends StatefulWidget {
  const PlusPersonPanel({super.key, required this.member, required this.playing, required this.person});

  final PlusCastMember member;

  /// The film or the show they are in right now.
  final String playing;
  final Future<PlusPerson?> person;

  @override
  State<PlusPersonPanel> createState() => _PlusPersonPanelState();
}

class _PlusPersonPanelState extends State<PlusPersonPanel> {
  static const _card = 182.0, _gap = 26.0;
  final _focus = FocusNode(debugLabel: 'PlusPersonPanel');
  final _scroll = ScrollController();
  PlusPerson? _person;
  bool _done = false;
  int _at = 0;
  double _u = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    unawaited(widget.person.then((p) {
      if (mounted) {
        setState(() {
          _person = p;
          _done = true;
        });
      }
    }));
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final key = event.logicalKey, titles = _person?.titles ?? const <PlusTitle>[];
    if (isActivateKey(event)) {
      if (titles.isNotEmpty) Navigator.of(context).pop(titles[_at]);
      return KeyEventResult.handled;
    }
    final sideways = key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight;
    if (!sideways) {
      return key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (event is KeyUpEvent || titles.isEmpty) return KeyEventResult.handled;
    final to = (_at + (key == LogicalKeyboardKey.arrowRight ? 1 : -1)).clamp(0, titles.length - 1);
    if (to != _at) {
      setState(() => _at = to);
      if (_scroll.hasClients) {
        final pos = _scroll.position, step = (_card + _gap) * _u;
        unawaited(_scroll.animateTo(
          ((to + 1) * step - pos.viewportDimension + step / 2).clamp(0.0, pos.maxScrollExtent),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        ));
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    // Drawn for a screen of 1920 x 1080; a quarter of the picture stays in view above.
    final u = _u = math.min(screen.height / 1080, screen.width / 1920);
    final person = _person, member = widget.member;
    const grey = Color(0xFFB9B9B9);
    TextStyle style(double size, {Color color = Colors.white, FontWeight weight = FontWeight.w400, double? height}) =>
        TextStyle(fontSize: size * u, color: color, fontWeight: weight, height: height);
    final photo = member.image ?? (person?.photo == null ? null : 'https://image.tmdb.org/t/p/h632${person!.photo}');
    final here = [
      if ((person?.job ?? '').isNotEmpty) person!.job,
      if (member.role.isNotEmpty) widget.playing.isEmpty ? member.role : '${member.role} in ${widget.playing}',
    ].join('  ·  ');
    final titles = person?.titles ?? const <PlusTitle>[];
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: MediaQuery.withNoTextScaling(
        child: Material(
          color: const Color(0xFF121212),
          child: SizedBox(
            width: screen.width,
            height: 790 * u,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: EdgeInsets.fromLTRB(56 * u, 44 * u, 0, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 300 * u,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _Picture(url: photo, width: 300 * u, height: 450 * u, icon: Icons.person_outline, radius: 10 * u),
                      if ((person?.born ?? '').isNotEmpty) ...[
                        SizedBox(height: 22 * u),
                        Text('Born', style: style(25, weight: FontWeight.w600, height: 1.4)),
                        Text(person!.born, maxLines: 5, overflow: TextOverflow.ellipsis, style: style(25, color: grey, height: 1.4)),
                      ],
                    ]),
                  ),
                  SizedBox(width: 44 * u),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style(58, weight: FontWeight.w700, height: 1.05)),
                      SizedBox(height: 10 * u),
                      Text(here, maxLines: 1, overflow: TextOverflow.ellipsis, style: style(27, color: grey, height: 1.25)),
                      SizedBox(height: 14 * u),
                      SizedBox(
                        height: 108 * u,
                        child: Padding(
                          padding: EdgeInsets.only(right: 56 * u),
                          child: Text(
                            !_done ? 'Loading…' : (person?.bio ?? '').isEmpty && titles.isEmpty ? 'Nothing more is known' : person?.bio ?? '',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: style(25, color: const Color(0xFFDDDDDD), height: 1.42),
                          ),
                        ),
                      ),
                      if (titles.isNotEmpty) ...[
                        SizedBox(height: 28 * u),
                        Row(children: [
                          Container(width: 7 * u, height: 32 * u, color: const Color(0xFFF5C518)),
                          SizedBox(width: 16 * u),
                          Text('Known for', style: style(32, weight: FontWeight.w700, height: 1)),
                        ]),
                        SizedBox(height: 10 * u),
                        Expanded(
                          child: ListView.separated(
                            controller: _scroll,
                            scrollDirection: Axis.horizontal,
                            // Room for the frame around the chosen one.
                            padding: EdgeInsets.fromLTRB(10 * u, 10 * u, 56 * u, 0),
                            itemCount: titles.length,
                            separatorBuilder: (_, _) => SizedBox(width: _gap * u),
                            itemBuilder: (_, i) => GestureDetector(
                              onTap: () => Navigator.of(context).pop(titles[i]),
                              child: _TitleCard(title: titles[i], chosen: i == _at, width: _card * u, u: u, style: style),
                            ),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({required this.title, required this.chosen, required this.width, required this.u, required this.style});

  final PlusTitle title;
  final bool chosen;
  final double width, u;
  final TextStyle Function(double size, {Color color, FontWeight weight, double? height}) style;

  @override
  Widget build(BuildContext context) {
    Widget line(String text, TextStyle s) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: s);
    const grey = Color(0xFFA5A5A5);
    return SizedBox(
      width: width,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Painted around the poster and takes no room, so nothing moves.
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8 * u),
            border: chosen ? Border.all(color: Colors.white, width: 5 * u, strokeAlign: BorderSide.strokeAlignOutside) : null,
          ),
          child: Stack(children: [
            _Picture(
              url: title.poster == null ? null : 'https://image.tmdb.org/t/p/w342${title.poster}',
              width: width,
              height: width * 1.5,
              icon: Icons.movie_outlined,
              radius: 8 * u,
            ),
            if (title.itemId != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: EdgeInsets.symmetric(vertical: 6 * u),
                  decoration: BoxDecoration(
                    color: const Color(0xD9000000),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(8 * u)),
                  ),
                  alignment: Alignment.center,
                  child: Text('On your server', style: style(18, color: const Color(0xFF7DDC8C), weight: FontWeight.w600)),
                ),
              ),
          ]),
        ),
        SizedBox(height: 12 * u),
        Row(children: [
          Icon(Icons.star_rounded, size: 28 * u, color: const Color(0xFFF5C518)),
          SizedBox(width: 5 * u),
          Text(title.rating?.toStringAsFixed(1) ?? '–', style: style(25, weight: FontWeight.w700, height: 1.15)),
        ]),
        SizedBox(height: 3 * u),
        line(title.title, style(22, weight: FontWeight.w600, height: 1.2)),
        line(title.role.isEmpty ? title.year : title.role, style(20, color: grey, height: 1.25)),
        if (title.role.isNotEmpty) line(title.year, style(20, color: grey, height: 1.25)),
      ]),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.url, required this.width, required this.height, required this.icon, required this.radius});

  final String? url;
  final double width, height, radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final blank = Center(child: Icon(icon, size: width * 0.35, color: const Color(0xFF6B6B6B)));
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: const Color(0xFF2A2A2A),
        child: SizedBox(
          width: width,
          height: height,
          child: url == null ? blank : BoundedNetworkImage(imageUrl: url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => blank),
        ),
      ),
    );
  }
}
