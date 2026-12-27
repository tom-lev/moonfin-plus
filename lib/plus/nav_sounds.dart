// Moonfin+: soft sounds for moving around with the remote on a TV: a round tick from card to card (a little lower between
// rows), a fuller one when something opens, and a low one going back. Quiet while a player is on screen, quieter while a
// key is held. The volume is on the home server's settings page ('navSounds', 0 = off).
//
// A key only arms a sound; it plays when the selection really moved. Most screens move the focus itself, and rows that
// keep one focus and move a selection inside it (LockedFocusRow) call [PlusNavSounds.moved].

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../ui/navigation/app_router.dart';
import '../util/focus/dpad_keys.dart';
import '../util/platform_detection.dart';
import 'text_sizes.dart';

class PlusNavSounds {
  PlusNavSounds._();

  static const _channel = MethodChannel('org.moonfin.plus/nav_sounds');
  static const _baseVolume = 0.35;
  static const _moveWithin = Duration(milliseconds: 300);
  static const _routeWithin = Duration(milliseconds: 1500); // a page may load a little before it opens
  static const _heldGap = Duration(milliseconds: 90);

  static bool _started = false;
  static bool _armed = false; // an arrow was pressed and hasn't sounded yet
  static bool _vertical = false, _held = false, _second = false;
  static DateTime _arrowAt = DateTime(0), _selectAt = DateTime(0), _backAt = DateTime(0), _playedAt = DateTime(0);
  static FocusNode? _focus;
  static int _depth = 0;
  static final _random = math.Random();

  static void start() {
    if (_started || kIsWeb || defaultTargetPlatform != TargetPlatform.android || !PlatformDetection.isTV) return;
    _started = true;
    PlusTextSizes.instance.ensureStarted();
    unawaited(_channel.invokeMethod<void>('load').catchError((Object _) {}));
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_onFocus);
    _depth = _routes();
    appRouter.routerDelegate.addListener(_onRoute);
  }

  static int _routes() => appRouter.routerDelegate.currentConfiguration.matches.length;

  static bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final key = event.logicalKey;
    final now = DateTime.now();
    if (key.isDirectional) {
      _armed = true;
      _arrowAt = now;
      _vertical = key.isUpKey || key.isDownKey;
      _held = event is KeyRepeatEvent;
    } else if (key.isBackKey) {
      _backAt = now;
    } else if (key.isSelectKey) {
      _selectAt = now;
    }
    return false; // only listening
  }

  static void _onFocus() {
    final focus = FocusManager.instance.primaryFocus;
    if (identical(focus, _focus)) return;
    _focus = focus;
    moved();
  }

  /// The selection moved. Sounds once per arrow press.
  static void moved() {
    if (!_armed) return;
    _armed = false;
    final now = DateTime.now();
    if (now.difference(_arrowAt) > _moveWithin || PlayerRouteObserver.instance.isPlayerActive.value) return;
    if (_held && now.difference(_playedAt) < _heldGap) return;
    _second = !_second;
    _play(_vertical ? 'row' : (_second ? 'move1' : 'move2'), gain: _held ? 0.6 : 1);
  }

  static void _onRoute() {
    final depth = _routes();
    final was = _depth;
    _depth = depth;
    final now = DateTime.now();
    if (depth > was && now.difference(_selectAt) < _routeWithin) {
      _selectAt = DateTime(0);
      _play('open');
    } else if (depth < was && now.difference(_backAt) < _routeWithin) {
      _backAt = DateTime(0);
      _play('back');
    }
  }

  static void _play(String sound, {double gain = 1}) {
    final level = PlusTextSizes.instance.size('navSounds');
    if (level == 0 || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    _playedAt = DateTime.now();
    unawaited(_channel.invokeMethod<void>('play', {
      'sound': sound,
      'volume': (_baseVolume * level * gain).clamp(0.0, 1.0),
      'rate': 0.98 + _random.nextDouble() * 0.04, // never exactly the same twice
    }).catchError((Object _) {}));
  }
}
