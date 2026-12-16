// Moonfin+: motion for cards and the pages they open.
//
// PlusDepthFocus: the focused card lifts out of the screen. It tilts a little in 3D, casts a deeper shadow, and a
// sweep of light runs across it once when focus lands on it.
//
// PlusCardOrigin + plusCardZoomPage: opening a title from a card grows that card's picture from its place on screen
// until it fills the screen, and the title's page fades in over it. Going back runs the same motion in reverse, into
// the card. Works with every details style, since it doesn't depend on where a style puts its poster.
//
// The hooks in the official code are one line each (media_card.dart, app_router.dart).

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../ui/widgets/image_source.dart';
import 'text_sizes.dart';

// ---------------------------------------------------------------------------------------------------------------
// Depth on focus

class PlusDepthFocus extends StatefulWidget {
  const PlusDepthFocus({super.key, required this.active, required this.aspectRatio, required this.child});

  final bool active;

  /// Width / height of the card's picture. Wide cards tilt less.
  final double aspectRatio;
  final Widget child;

  @override
  State<PlusDepthFocus> createState() => _PlusDepthFocusState();
}

class _PlusDepthFocusState extends State<PlusDepthFocus> with TickerProviderStateMixin {
  late final _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  late final _sheen = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  late final _liftCurve = CurvedAnimation(parent: _lift, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _lift.value = 1;
    }
  }

  @override
  void didUpdateWidget(PlusDepthFocus old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _lift.forward();
      _sheen.forward(from: 0);
    } else if (!widget.active && old.active) {
      _lift.reverse();
      _sheen.stop();
      _sheen.value = 0;
    }
  }

  @override
  void dispose() {
    _lift.dispose();
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = ThemeRegistry.active.borders.cardRadius;
    // A card that widens on focus (Carousel and Modern rows) is measured, not taken from its resting shape.
    return LayoutBuilder(builder: (context, box) {
      final wide = box.hasBoundedHeight && box.maxHeight > 0 && box.maxWidth.isFinite
          ? box.maxWidth / box.maxHeight > 1.05
          : widget.aspectRatio > 1;
      return _build(wide, radius);
    });
  }

  Widget _build(bool wide, BorderRadius radius) {
    return AnimatedBuilder(
      animation: Listenable.merge([_liftCurve, _sheen]),
      child: widget.child,
      builder: (context, child) {
        final t = _liftCurve.value;
        if (t == 0) return child!;
        // How strong each effect is, from the home server's settings page (1 = as designed, 0 = off).
        final sizes = PlusTextSizes.instance;
        final tilt = sizes.size('cardTilt'), shadow = sizes.size('cardShadow'), shine = sizes.size('cardShine');
        final angle = (wide ? 0.12 : 0.24) * t * tilt;
        final s = shine == 0 ? 0.0 : _sheen.value;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0024)
            ..rotateY(-angle)
            ..rotateX(angle * 0.45),
          child: Stack(clipBehavior: Clip.none, children: [
            // The shadow the lifted card throws down and to the left.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: (0.55 * t * shadow).clamp(0.0, 1.0)),
                        blurRadius: 28 * t * shadow,
                        offset: Offset(-12 * t * shadow, 22 * t * shadow),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            child!,
            // One sweep of light across the picture as focus lands.
            if (s > 0 && s < 1)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: radius,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(-1.0 + 3.2 * s - 0.6, -1),
                          end: Alignment(-1.0 + 3.2 * s + 0.6, 1),
                          colors: [
                            Colors.white.withValues(alpha: 0),
                            Colors.white.withValues(alpha: (0.28 * shine * (1 - (2 * s - 1).abs())).clamp(0.0, 1.0)),
                            Colors.white.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Card -> page zoom

/// Where a card's picture was on screen when it was opened, and the picture.
class PlusCardSource {
  PlusCardSource(this.rect, this.imageUrl, this.at);
  final Rect rect;
  final String imageUrl;
  final DateTime at;
}

class PlusCardOrigin {
  PlusCardOrigin._();

  static PlusCardSource? _pending;

  /// Pages that open with the zoom, by page key, so a page built again keeps the same kind of page (a different
  /// kind with the same key would make the navigator rebuild the screen).
  static final Map<LocalKey, PlusCardSource> _byPage = {};

  /// Called when a card is opened: where its picture is on screen, and the picture.
  static void mark(BuildContext? imageContext, String? imageUrl) {
    _pending = null;
    if (imageContext == null || imageUrl == null || imageUrl.isEmpty || !imageContext.mounted) return;
    final box = imageContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (rect.isEmpty) return;
    _pending = PlusCardSource(rect, imageUrl, DateTime.now());
    // Start loading the large picture now, while the page is being built.
    precacheImage(offlineAwareImageProvider(imageUrl, maxWidth: 640), imageContext).catchError((Object _) {});
  }

  /// The card the page with [pageKey] was opened from, if it was opened from a card a moment ago.
  static PlusCardSource? forPage(LocalKey pageKey) {
    final known = _byPage[pageKey];
    if (known != null) return known;
    final p = _pending;
    _pending = null;
    if (p == null || DateTime.now().difference(p.at) > const Duration(milliseconds: 1500)) return null;
    if (_byPage.length > 30) _byPage.remove(_byPage.keys.first);
    return _byPage[pageKey] = p;
  }
}

/// The title page as a zoom out of the card it was opened from, or null when it wasn't opened from a card.
Page<void>? plusCardZoomPage(GoRouterState state, Widget child) {
  final origin = PlusCardOrigin.forPage(state.pageKey);
  // The zoom's length from the settings page (1 = as designed, 0 = off: the page opens the usual way).
  final zoom = PlusTextSizes.instance.size('pageZoom');
  if (origin == null || zoom == 0) return null;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    arguments: <String, String>{...state.pathParameters, ...state.uri.queryParameters},
    restorationId: state.pageKey.value,
    transitionDuration: Duration(milliseconds: (560 * zoom).round()),
    reverseTransitionDuration: Duration(milliseconds: (420 * zoom).round()),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        _CardZoom(animation: animation, origin: origin, child: child),
    child: child,
  );
}

class _CardZoom extends StatelessWidget {
  const _CardZoom({required this.animation, required this.origin, required this.child});
  final Animation<double> animation;
  final PlusCardSource origin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final grow = CurvedAnimation(parent: animation, curve: const Interval(0, .8, curve: Curves.easeOutCubic),
        reverseCurve: const Interval(0, .8, curve: Curves.easeInCubic));
    final fade = CurvedAnimation(parent: animation, curve: const Interval(.42, 1, curve: Curves.easeOut),
        reverseCurve: const Interval(.5, 1, curve: Curves.easeIn));
    return LayoutBuilder(builder: (context, box) {
      final full = Offset.zero & box.biggest;
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, page) {
          final g = grow.value;
          // The tree keeps the same shape all the way through, so the page is never rebuilt from scratch; once the
          // motion is done the picture is simply not painted.
          final done = animation.status == AnimationStatus.completed;
          final rect = Rect.lerp(origin.rect, full, g)!;
          return Stack(children: [
            Positioned.fromRect(
              rect: rect,
              child: Visibility(
                visible: !done,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12 * (1 - g)),
                  child: Stack(fit: StackFit.expand, children: [
                    Image(image: offlineAwareImageProvider(origin.imageUrl, maxWidth: 640), fit: BoxFit.cover,
                        gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    ColoredBox(color: Colors.black.withValues(alpha: .6 * g)),
                  ]),
                ),
              ),
            ),
            Opacity(opacity: done ? 1 : fade.value, child: page),
          ]);
        },
      );
    });
  }
}
