import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/esim_card_art.dart';
import '../../shared/decode_width.dart';

/// Where a flag sits around the globe, in globe radii from its centre: across
/// (towards the text is positive), down, and the disc's own size.
const _flagSpots = [
  (-0.84, -0.56, 0.42),
  (0.98, 0.20, 0.36),
  (0.60, 0.70, 0.32),
  (-1.02, 0.36, 0.32),
  (-0.46, 0.78, 0.26),
];

/// The still part of the picture, drawn once by [EsimBannerStillPainter] and
/// shipped as an image: the globe and the eSIM card with its shadow. (The
/// glow behind them is one gradient, drawn live by [EsimBannerGlowPainter]
/// and never repainted: in a palette image it banded.) Drawn live, the card's shadow, the globe's clip and the glow's
/// gradient were redrawn on every frame of the plane's flight and dropped
/// frames on slower phones; an image costs one texture. Regenerate it with
/// `RENDER_ESIM_BANNER=1 flutter test test/tool/esim_banner_still_test.dart`.
const esimBannerStillAsset = 'assets/esim/banner_still.png';

/// The image's side in globe radii: the globe and its outline.
const esimBannerStillSpan = 2.04;

/// The glow's radius in globe radii.
const _glowSpan = 2.2 / 1.5;

/// The eSIM picture with the flags of where people go: a globe, an eSIM card
/// over it, a plane on its route, and the destinations' flags around them. It
/// fills its box, which sits at the banner's end. Only the route and the
/// plane are drawn live ([EsimBannerArtPainter]); the rest is
/// [esimBannerStillAsset].
class EsimBannerArt extends StatelessWidget {
  const EsimBannerArt({
    super.key,
    required this.countries,
    this.flight = const AlwaysStoppedAnimation(1),
  });

  /// Country codes, most wanted first; as many as there is room for show.
  final List<String> countries;
  final Animation<double> flight;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final side = rtl ? 1.0 : -1.0;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final globe = EsimBannerArtPainter.globeRadius(size);
        final centre = EsimBannerArtPainter.centreOf(size);
        // A narrow box has room for three.
        final room = size.width >= globe * 2.5 ? _flagSpots.length : 3;
        final shown = math.min(room, countries.length);
        // Small, the flags are drawn a little larger to stay readable.
        final grow = globe < 80 ? 1.2 : 1.0;
        final still = globe * esimBannerStillSpan;
        final pixels = (still * MediaQuery.devicePixelRatioOf(context)).ceil();
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(painter: EsimBannerGlowPainter(centre, globe)),
            ),
            Positioned(
              left: centre.dx - still / 2,
              top: centre.dy - still / 2,
              width: still,
              height: still,
              child: Image.asset(
                esimBannerStillAsset,
                // Decoded at the size it shows, not the file's.
                cacheWidth: translucentDecodeWidth(pixels),
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                excludeFromSemantics: true,
              ),
            ),
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: flight,
                  builder: (context, _) => CustomPaint(
                    painter: EsimBannerArtPainter(
                      flight:
                          0.04 +
                          Curves.easeInOutCubic.transform(flight.value) * 0.96,
                      rtl: rtl,
                    ),
                  ),
                ),
              ),
            ),
            for (var i = 0; i < shown; i++)
              Positioned(
                left:
                    centre.dx +
                    side * _flagSpots[i].$1 * globe -
                    _flagSpots[i].$3 * globe * grow / 2,
                top:
                    centre.dy +
                    _flagSpots[i].$2 * globe -
                    _flagSpots[i].$3 * globe * grow / 2,
                child: _FlagDisc(
                  country: countries[i],
                  size: _flagSpots[i].$3 * globe * grow,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FlagDisc extends StatelessWidget {
  const _FlagDisc({required this.country, required this.size});

  final String country;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(math.max(1.5, size * 0.06)),
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white,
      // A hard shadow, no blur: five blurred discs were redrawn with the
      // banner and cost more than the rest of it.
      boxShadow: [BoxShadow(color: Color(0x4D001F1B), offset: Offset(0, 2.5))],
    ),
    child: EsimFlag(country: country, width: size),
  );
}

const _amber = Color(0xFFF0A93C);
const _mint = Color(0xFFE6F5F1);
const _teal = Color(0xFF0F766E);

/// The picture's live part: a plane on a dashed route over the globe.
/// [flight] runs from 0 to 1 as the plane arrives. Its geometry follows the
/// still image's ([EsimBannerStillPainter]).
class EsimBannerArtPainter extends CustomPainter {
  const EsimBannerArtPainter({required this.flight, required this.rtl});

  final double flight;
  final bool rtl;

  /// The globe's radius in a box of [size]: it fills the box's height, and
  /// leaves room either side for the flags.
  static double globeRadius(Size size) =>
      math.min(size.height * 0.5, size.width * 0.42);

  static Offset centreOf(Size size) =>
      Offset(size.width / 2, size.height * 0.54);

  @override
  void paint(Canvas canvas, Size size) {
    final side = rtl ? 1.0 : -1.0;
    final radius = globeRadius(size) / 1.5;
    _route(canvas, centreOf(size), radius, side);
  }

  /// Where the route is at [t]: a bow rising from behind the card, over the
  /// globe, towards the text.
  Offset _on(double t, Offset centre, double radius, double side) {
    final start = centre + Offset(-side * radius * 0.95, radius * 0.25);
    final control = centre + Offset(-side * radius * 0.35, -radius * 1.85);
    final end = centre + Offset(side * radius * 1.0, -radius * 0.95);
    final u = 1 - t;
    return start * (u * u) + control * (2 * u * t) + end * (t * t);
  }

  /// The plane's glyph, laid out once per size: a text layout on every
  /// frame of the flight was its own cost.
  static final _planes = <int, TextPainter>{};

  static TextPainter _plane(double fontSize) {
    final key = (fontSize * 4).round();
    return _planes[key] ??= () {
      if (_planes.length > 8) {
        for (final old in _planes.values) {
          old.dispose();
        }
        _planes.clear();
      }
      const icon = Icons.flight_rounded;
      return TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: key / 4,
            color: Colors.white,
          ),
        ),
      )..layout();
    }();
  }

  void _route(Canvas canvas, Offset centre, double radius, double side) {
    final dash = Paint()
      ..color = _amber
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    const dashes = 22;
    for (var i = 0; i < dashes; i += 2) {
      final from = i / dashes;
      if (from >= flight) {
        break;
      }
      final to = math.min((i + 1) / dashes, flight);
      canvas.drawLine(
        _on(from, centre, radius, side),
        _on(to, centre, radius, side),
        dash,
      );
    }
    final at = _on(flight, centre, radius, side);
    final ahead = _on(math.min(flight + 0.02, 1), centre, radius, side);
    final behind = _on(math.max(flight - 0.02, 0), centre, radius, side);
    final heading = (ahead - behind).direction;
    final plane = _plane(radius * 0.38);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    // The glyph points up.
    canvas.rotate(heading + math.pi / 2);
    plane.paint(canvas, Offset(-plane.width / 2, -plane.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(EsimBannerArtPainter oldDelegate) =>
      oldDelegate.flight != flight || oldDelegate.rtl != rtl;
}

/// The amber glow behind the globe, centred on [centre]; painted once.
class EsimBannerGlowPainter extends CustomPainter {
  const EsimBannerGlowPainter(this.centre, this.globe);

  final Offset centre;
  final double globe;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = globe * _glowSpan;
    canvas.drawCircle(
      centre,
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [_amber.withValues(alpha: 0.16), _amber.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: centre, radius: reach)),
    );
  }

  @override
  bool shouldRepaint(EsimBannerGlowPainter oldDelegate) =>
      oldDelegate.centre != centre || oldDelegate.globe != globe;
}

/// The picture's still part, in the mark's vocabulary (a mint card, an amber
/// accent, the same soft shadow): a glow, a globe and an eSIM card lying over
/// it, centred in a square [esimBannerStillSpan] globe radii wide. It is not
/// drawn by the app: it renders [esimBannerStillAsset].
class EsimBannerStillPainter extends CustomPainter {
  const EsimBannerStillPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final globe = size.shortestSide / esimBannerStillSpan;
    final radius = globe / 1.5;
    final centre = size.center(Offset.zero);
    _globe(canvas, centre, globe);
    _card(canvas, centre + Offset(0, radius * 0.1), radius);
  }

  void _globe(Canvas canvas, Offset centre, double radius) {
    final rect = Rect.fromCircle(center: centre, radius: radius);
    canvas.drawCircle(
      centre,
      radius,
      Paint()..color = Colors.white.withValues(alpha: 0.07),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.22);
    canvas.drawCircle(centre, radius, line);
    // Meridians, then parallels clipped to the sphere.
    for (final squeeze in [0.34, 0.72]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: centre,
          width: radius * 2 * squeeze,
          height: radius * 2,
        ),
        line,
      );
    }
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    for (final lat in [-0.55, 0.0, 0.55]) {
      canvas.drawLine(
        centre + Offset(-radius, radius * lat),
        centre + Offset(radius, radius * lat),
        line,
      );
    }
    canvas.restore();
  }

  /// An eSIM card: the SIM's cut corner, an amber contact plate, and the
  /// signal it brings.
  void _card(Canvas canvas, Offset centre, double radius) {
    final width = radius * 0.98;
    final height = width * 1.26;
    final cut = width * 0.26;
    final corner = Radius.circular(width * 0.12);
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(-0.16);
    final left = -width / 2, top = -height / 2;
    final right = width / 2, bottom = height / 2;
    final card = Path()
      ..moveTo(left + corner.x, top)
      ..lineTo(right - cut, top)
      ..lineTo(right, top + cut)
      ..lineTo(right, bottom - corner.y)
      ..arcToPoint(Offset(right - corner.x, bottom), radius: corner)
      ..lineTo(left + corner.x, bottom)
      ..arcToPoint(Offset(left, bottom - corner.y), radius: corner)
      ..lineTo(left, top + corner.y)
      ..arcToPoint(Offset(left + corner.x, top), radius: corner)
      ..close();
    canvas.drawShadow(card, const Color(0xFF00241F), 10, true);
    canvas.drawPath(card, Paint()..color = _mint);

    // The contact plate.
    final plate = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, height * 0.14),
        width: width * 0.60,
        height: height * 0.42,
      ),
      Radius.circular(width * 0.08),
    );
    canvas.drawRRect(plate, Paint()..color = _amber);
    final contacts = Paint()
      ..color = const Color(0xFF8A5A14).withValues(alpha: 0.55)
      ..strokeWidth = 1.1;
    final box = plate.outerRect;
    canvas.drawLine(
      Offset(box.left, box.center.dy),
      Offset(box.right, box.center.dy),
      contacts,
    );
    for (final x in [box.left + box.width / 3, box.left + box.width * 2 / 3]) {
      canvas.drawLine(Offset(x, box.top), Offset(x, box.bottom), contacts);
    }

    // The signal, over the plate.
    final signal = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = _teal;
    final source = Offset(-width * 0.06, -height * 0.13);
    canvas.drawCircle(source, 1.6, Paint()..color = _teal);
    for (final reach in [width * 0.14, width * 0.25]) {
      canvas.drawArc(
        Rect.fromCircle(center: source, radius: reach),
        -math.pi * 0.78,
        math.pi * 0.56,
        false,
        signal,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(EsimBannerStillPainter oldDelegate) => false;
}
