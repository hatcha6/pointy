import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../design/cards_tokens.dart';
import '../../shared/renderer_thread.dart';
import '../brand/brand_light.dart';

/// Gets the browser ready to draw what the app will draw, before anyone taps
/// or scrolls to it.
///
/// Where the app draws on the page's own thread (Safari on an iPhone), the
/// browser prepares each kind of drawing (a free-form shape, a blur of a
/// given reach, a soft clip, a colour matrix, the letters of a text style)
/// the first time it is asked for it, and the whole app waits meanwhile,
/// once. Measured on the owner's iPhone (Nov 2026), one at a time: the first
/// free-form shape (a path) 665 ms, and the shelf froze that long as the
/// eSIM banner's card came into view; the brand page's light 440 ms the
/// first time it came on; each text style the shelf does not use, ~100 ms
/// in the middle of the first brand page opening.
///
/// So the shapes and effects are drawn in the app's very first frame, while
/// the page's own splash still covers the screen: the splash stays a little
/// longer, and nothing on a screen anyone can touch ever stops for them. The
/// text styles, cheaper one by one, are drawn later, one at a time, only
/// while nobody touches the screen and nothing moves. Each is small, in a
/// corner or across the top, all but transparent, and gone the next frame.
///
/// The effects are the ones [ContainerPageRoute], [AmbientLight],
/// [BrandCardStage], the buy bar and the shelf's eSIM banner use; an effect
/// new to the app belongs here too, once measured (the preview's
/// `?screen=raster-lab` times one drawing at a time). Off the web, and where
/// the app draws on a thread of its own, it is [child] and nothing else.
class WebWarmUp extends StatefulWidget {
  const WebWarmUp({super.key, required this.child});

  final Widget child;

  /// Tests draw it off the web.
  @visibleForTesting
  static bool? debugNeeded;

  @override
  State<WebWarmUp> createState() => _WebWarmUpState();
}

class _WebWarmUpState extends State<WebWarmUp> {
  static bool get _needed =>
      WebWarmUp.debugNeeded ?? (kIsWeb && !drawsOnOwnThread);

  /// Frames left with the effects drawn: the first two.
  int _effects = 0;

  /// The text style drawn this frame, if any (an index into
  /// [_Letters.styles]), and the next one to draw.
  int? _letters;
  int _nextLetters = 0;

  Timer? _idle;

  /// Ticks of [_idle] in a row with no finger and nothing moving: counted,
  /// not timed, as with nothing moving there are no frames to time it by.
  int _quiet = 0;
  int _fingers = 0;

  @override
  void initState() {
    super.initState();
    if (!_needed) {
      return;
    }
    _effects = 2;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _idle = Timer.periodic(const Duration(milliseconds: 400), (_) => _tick());
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    final idle = _idle;
    if (idle == null) {
      return;
    }
    idle.cancel();
    _idle = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  void _onPointer(PointerEvent event) {
    _quiet = 0;
    if (event is PointerDownEvent) {
      _fingers++;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _fingers = math.max(0, _fingers - 1);
    }
  }

  /// Draws the next text style once nothing has moved or been touched for a
  /// while: then its cost stops nothing anyone is watching.
  void _tick() {
    if (!mounted || _effects > 0 || _letters != null) {
      return;
    }
    if (_nextLetters >= _Letters.styles.length) {
      _stop();
      return;
    }
    if (_fingers > 0 || SchedulerBinding.instance.transientCallbackCount > 0) {
      _quiet = 0;
      return;
    }
    // A second and a half of nothing.
    if (++_quiet >= 4) {
      _quiet = 0;
      setState(() => _letters = _nextLetters++);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_needed) {
      return widget.child;
    }
    if (_effects > 0 || _letters != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            if (_effects > 0) {
              _effects--;
            } else {
              _letters = null;
            }
          });
        }
      });
    }
    final letters = _letters;
    // Always the same stack, what is drawn its last child only while drawn,
    // so the app under it never changes its place in the tree.
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        if (_effects > 0)
          const Positioned(
            left: 0,
            top: 0,
            // Big enough for every shadow to keep a shape: the hero
            // shadow pulls in 12 a side, and an empty one throws.
            width: 64,
            height: 64,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Opacity(opacity: 0.01, child: _Effects()),
              ),
            ),
          )
        else if (letters != null)
          // Letters are drawn only where they show: across the top, at
          // their own size.
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Opacity(opacity: 0.01, child: _Letters(style: letters)),
              ),
            ),
          ),
      ],
    );
  }
}

/// Every Arabic letter in each of its joined forms, the digits and the
/// currency, in one of the text styles the brand page uses and the shelf
/// does not.
class _Letters extends StatelessWidget {
  const _Letters({required this.style});

  final int style;

  static final styles = <TextStyle? Function(TextTheme)>[
    (t) => t.titleLarge,
    (t) => t.headlineMedium,
    (t) => t.labelLarge,
    (t) => t.labelSmall,
  ];

  static const _joining = 'بتثجحخسشصضطظعغفقكلمنهيئ';
  static const _right = 'اأإآدذرزوؤةى';

  static final String _all = [
    for (final c in _joining.split('')) '$c$c$c $c',
    for (final c in _right.split('')) 'ب$c $c',
    'لا بلا ء',
    '0123456789 ٠١٢٣٤٥٦٧٨٩ د.ل . ، % + − ×',
  ].join(' ');

  @override
  Widget build(BuildContext context) =>
      Text(_all, style: styles[style](Theme.of(context).textTheme));
}

/// A free-form shape: the first one the app draws costs the browser the
/// most of all (the eSIM banner's card was the shelf's first).
class _Shape extends CustomPainter {
  const _Shape();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFF0A93C);
    canvas.drawPath(
      Path()
        ..moveTo(8, 8)
        ..lineTo(size.width - 16, 8)
        ..lineTo(size.width - 8, 16)
        ..arcToPoint(
          Offset(size.width - 16, size.height - 8),
          radius: const Radius.circular(8),
        )
        ..lineTo(8, size.height - 8)
        ..close(),
      paint,
    );
    canvas.drawLine(
      const Offset(10, 30),
      const Offset(40, 50),
      paint
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Shape oldDelegate) => false;
}

/// One of each: what the brand page, its opening and the shelf draw.
class _Effects extends StatelessWidget {
  const _Effects();

  static const _art = ColoredBox(color: Color(0xFF0F766E));

  @override
  Widget build(BuildContext context) {
    final round = BorderRadius.circular(CardsRadii.tile);
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        const CustomPaint(painter: _Shape()),
        // The container: its scrim, its shadow, its rounded clip.
        const ColoredBox(color: Color(0x47000000)),
        DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(borderRadius: round, child: _art),
        ),
        // The brand page's light ([AmbientLight]).
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.4, 1],
            colors: [Colors.white, Color(0x8CFFFFFF), Colors.transparent],
          ).createShader(rect),
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 64, sigmaY: 64),
              child: const ColorFiltered(
                colorFilter: AmbientLight.richer,
                child: _art,
              ),
            ),
          ),
        ),
        // The pool under the card ([BrandCardStage]).
        ImageFiltered(
          imageFilter: ImageFilter.blur(
            sigmaX: 22,
            sigmaY: 22,
            tileMode: TileMode.decal,
          ),
          child: ClipRRect(borderRadius: round, child: _art),
        ),
        // The shelf's eSIM banner: a flag disc's shadow.
        const DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x73001F1B),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
        ),
        // The buy bar's glass, and the card's own shadow.
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: round,
            boxShadow: CardsShadows.hero,
          ),
          child: ClipRRect(
            borderRadius: round,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}
