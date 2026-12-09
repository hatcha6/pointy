import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import 'mail_art.dart';
import '../../shared/decode_width.dart';

/// The mail picture, drawn once by [MailBannerStillPainter] and shipped as an
/// image: an opened envelope, a code slip rising out of it, its shadow, its
/// glow and the sparkles. Drawn live, the shadows, the blurred glow and the
/// paths cost what the eSIM banner's did: redrawn with every frame of a
/// scroll, and on Safari the first path froze the shelf as the banner came
/// into view. An image is one texture. Only the code on the slip is live
/// ([MailArt]). Regenerate it with
/// `RENDER_MAIL_BANNER=1 flutter test test/tool/mail_banner_still_test.dart`.
const mailBannerStillAsset = 'assets/temp_mail/banner_still.png';

/// The whole picture leans this far (radians), the slip's code with it.
const mailArtTilt = -0.09;

/// The middle of the slip's code, as a share of the picture's side, before
/// the tilt; and the room the code has there.
const _slipCode = Offset(0.5, 0.345);
const _slipCodeWidth = 0.44;
const _slipCodeHeight = 0.12;

/// The picture of [mailBannerStillAsset], with [code] on its slip: a sample
/// on the shelf's banner before there is a box, the real code once one comes.
/// It is square and fills the side it is given.
class MailArt extends StatelessWidget {
  const MailArt({super.key, required this.code});

  /// The words on the slip, as shown (`482 913`).
  final String code;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, box.maxHeight);
        final pixels = (side * MediaQuery.devicePixelRatioOf(context)).ceil();
        // Where the code's middle lands once the picture leans.
        final from = _slipCode - const Offset(0.5, 0.5);
        final cos = math.cos(mailArtTilt);
        final sin = math.sin(mailArtTilt);
        final centre =
            Offset(
              from.dx * cos - from.dy * sin,
              from.dx * sin + from.dy * cos,
            ) +
            const Offset(0.5, 0.5);
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.asset(
                    mailBannerStillAsset,
                    // Decoded at the size it shows, not the file's.
                    cacheWidth: translucentDecodeWidth(pixels),
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned(
                  left: (centre.dx - _slipCodeWidth / 2) * side,
                  top: (centre.dy - _slipCodeHeight / 2) * side,
                  width: _slipCodeWidth * side,
                  height: _slipCodeHeight * side,
                  child: Transform.rotate(
                    angle: mailArtTilt,
                    child: FittedBox(
                      child: Text(
                        code,
                        maxLines: 1,
                        textDirection: TextDirection.ltr,
                        style:
                            PointyTypography.numeric(
                              Theme.of(context).textTheme.headlineMedium!,
                            ).copyWith(
                              color: mailDeep[1],
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The still picture, for the tool that writes [mailBannerStillAsset]. Never
/// painted by the app itself.
class MailBannerStillPainter extends CustomPainter {
  const MailBannerStillPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    Offset p(double x, double y) => Offset(x * s, y * s);
    Rect r(double l, double t, double rr, double b) =>
        Rect.fromLTRB(l * s, t * s, rr * s, b * s);
    Shader down(Rect rect, List<Color> colors) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(rect);

    // A soft light behind it all, so it lifts off the banner's indigo.
    final glow = Rect.fromCircle(center: p(0.5, 0.52), radius: 0.5 * s);
    canvas.drawCircle(
      glow.center,
      glow.width / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.26),
            Colors.white.withValues(alpha: 0.08),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(glow),
    );
    // Its shadow on the ground.
    canvas.drawOval(
      Rect.fromCenter(center: p(0.5, 0.9), width: 0.6 * s, height: 0.07 * s),
      Paint()
        ..color = const Color(0x66120F3D)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.022 * s),
    );

    canvas
      ..save()
      ..translate(s / 2, s / 2)
      ..rotate(mailArtTilt)
      ..translate(-s / 2, -s / 2);

    // The open flap, behind the slip.
    final flap = Path()
      ..moveTo(0.15 * s, 0.42 * s)
      ..lineTo(0.5 * s, 0.17 * s)
      ..lineTo(0.85 * s, 0.42 * s)
      ..close();
    canvas.drawPath(
      flap,
      Paint()
        ..shader = down(r(0.15, 0.17, 0.85, 0.42), const [
          Color(0xFFD9D5FF),
          Color(0xFFB4AEF8),
        ])
        ..strokeJoin = StrokeJoin.round,
    );
    // The envelope's back.
    final body = RRect.fromRectAndRadius(
      r(0.15, 0.4, 0.85, 0.84),
      Radius.circular(0.05 * s),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = down(body.outerRect, const [
          Color(0xFFA9A2F6),
          Color(0xFF8279E8),
        ]),
    );

    // The slip, with its own shadow on the envelope.
    final slip = RRect.fromRectAndRadius(
      r(0.22, 0.19, 0.78, 0.66),
      Radius.circular(0.035 * s),
    );
    canvas
      ..drawRRect(
        slip.shift(Offset(0, 0.012 * s)),
        Paint()
          ..color = const Color(0x4D1E1B4B)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.018 * s),
      )
      ..drawRRect(slip, Paint()..color = Colors.white);
    // The slip's own lines: a label over the code, two lines of text under.
    final ink = Paint()..color = const Color(0x594F46E5);
    final grey = Paint()..color = const Color(0xFFE6E4F7);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          r(0.4, 0.235, 0.6, 0.255),
          Radius.circular(0.01 * s),
        ),
        ink,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          r(0.3, 0.445, 0.7, 0.465),
          Radius.circular(0.01 * s),
        ),
        grey,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          r(0.36, 0.495, 0.64, 0.515),
          Radius.circular(0.01 * s),
        ),
        grey,
      );

    // The pocket in front, over the slip's foot.
    final pocket = Path()
      ..moveTo(0.15 * s, 0.5 * s)
      ..lineTo(0.5 * s, 0.69 * s)
      ..lineTo(0.85 * s, 0.5 * s)
      ..lineTo(0.85 * s, 0.84 * s)
      ..lineTo(0.15 * s, 0.84 * s)
      ..close();
    canvas
      ..save()
      ..clipRRect(body)
      ..drawPath(
        pocket.shift(Offset(0, -0.008 * s)),
        Paint()..color = const Color(0x331E1B4B),
      )
      ..drawPath(
        pocket,
        Paint()
          ..shader = down(r(0.15, 0.5, 0.85, 0.84), const [
            Color(0xFFFFFFFF),
            Color(0xFFE9E7FF),
          ]),
      );
    final crease = Paint()
      ..color = const Color(0xFFD8D4FA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.007 * s
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(p(0.17, 0.82), p(0.42, 0.66), crease)
      ..drawLine(p(0.83, 0.82), p(0.58, 0.66), crease)
      ..restore();

    // A new-mail badge on the envelope's corner, with a tick.
    final badge = p(0.82, 0.43);
    canvas
      ..drawCircle(badge, 0.085 * s, Paint()..color = Colors.white)
      ..drawCircle(badge, 0.068 * s, Paint()..color = mailAmber);
    final tick = Path()
      ..moveTo(badge.dx - 0.03 * s, badge.dy + 0.002 * s)
      ..lineTo(badge.dx - 0.008 * s, badge.dy + 0.024 * s)
      ..lineTo(badge.dx + 0.032 * s, badge.dy - 0.022 * s);
    canvas
      ..drawPath(
        tick,
        Paint()
          ..color = const Color(0xFF1E1B4B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.017 * s
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();

    // Sparkles around it, upright.
    _sparkle(canvas, p(0.12, 0.24), 0.05 * s, Colors.white);
    _sparkle(canvas, p(0.9, 0.17), 0.034 * s, mailAmber);
    _sparkle(
      canvas,
      p(0.09, 0.66),
      0.026 * s,
      Colors.white.withValues(alpha: 0.7),
    );
  }

  /// A four-pointed star.
  static void _sparkle(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final reach = i.isEven ? r : r * 0.3;
      final angle = -math.pi / 2 + i * math.pi / 4;
      final point = c + Offset(math.cos(angle), math.sin(angle)) * reach;
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(MailBannerStillPainter oldDelegate) => false;
}
