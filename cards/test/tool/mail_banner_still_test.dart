// Renders the temp mail's still picture to assets/temp_mail/banner_still.png
// (features/temp_mail/mail_banner_art.dart). Skipped in ordinary runs; run it
// after changing MailBannerStillPainter:
//
//   RENDER_MAIL_BANNER=1 flutter test test/tool/mail_banner_still_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/features/temp_mail/mail_banner_art.dart';

final _render = Platform.environment['RENDER_MAIL_BANNER'] == '1';

/// The file's side in pixels: the widest banner (about 300 px of picture)
/// at 3x.
const _pixels = 960;

/// The side it is drawn at, in logical pixels: a phone banner's picture, so
/// the shadows keep the softness they have on screen there.
const _logical = 160.0;

void main() {
  test('renders the temp mail still', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_pixels / _logical);
    const MailBannerStillPainter().paint(
      canvas,
      const Size.square(_logical),
    );
    final image = await recorder.endRecording().toImage(_pixels, _pixels);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(mailBannerStillAsset)
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: !_render);

  test('the shipped still exists and is square', () async {
    final bytes = File(mailBannerStillAsset).readAsBytesSync();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, frame.image.height);
    expect(frame.image.width, greaterThanOrEqualTo(768));
  });
}
