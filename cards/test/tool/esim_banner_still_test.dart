// Renders the eSIM banner's still picture to assets/esim/banner_still.png
// (features/esim/esim_banner_art.dart). Skipped in ordinary runs; run it
// after changing EsimBannerStillPainter:
//
//   RENDER_ESIM_BANNER=1 flutter test test/tool/esim_banner_still_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:pointy_cards/src/features/esim/esim_banner_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _render = Platform.environment['RENDER_ESIM_BANNER'] == '1';

/// The file's side in pixels: the widest banner (a 440 px picture box) at 3×
/// shows it about 1,000 px wide.
const _pixels = 1024;

/// The globe's radius it is drawn at, in logical pixels: between a phone's
/// banner (about 54) and a wide one's (up to 114).
const _globe = 72.0;

void main() {
  test('renders the eSIM banner still', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // Drawn at a phone banner's size and scaled up, so the lines and the
    // card's shadow keep the weight they have on screen.
    const logical = _globe * esimBannerStillSpan;
    canvas.scale(_pixels / logical);
    const EsimBannerStillPainter().paint(canvas, const Size.square(logical));
    final picture = recorder.endRecording();
    final image = await picture.toImage(_pixels, _pixels);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(esimBannerStillAsset).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: !_render);

  test('the shipped still exists and is square', () async {
    final bytes = File(esimBannerStillAsset).readAsBytesSync();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, frame.image.height);
    expect(frame.image.width, greaterThanOrEqualTo(768));
  });
}
