import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/core/analytics/analytics.dart';
import 'package:pointy_cards/src/core/analytics/frame_watch.dart';

class _Recorded extends NoAnalytics {
  final events = <(String, Map<String, Object>)>[];

  @override
  void capture(String event, [Map<String, Object> properties = const {}]) =>
      events.add((event, properties));
}

/// A frame whose build took [build] ms and raster [raster] ms.
FrameTiming _frame(double build, double raster) {
  final b = (build * 1000).round();
  final r = (raster * 1000).round();
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: b,
    rasterStart: b,
    rasterFinish: b + r,
    rasterFinishWallTime: b + r,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('budget follows the refresh rate, 60 Hz when unknown', () {
    expect(frameBudget(null).inMicroseconds, 16667);
    expect(frameBudget(120).inMicroseconds, 8333);
    expect(frameBudget(0).inMicroseconds, 16667);
  });

  test('slow frames are sent per screen, named after what ran', () {
    final analytics = _Recorded();
    final watch = FrameWatch(analytics, enabled: true)..start();
    addTearDown(watch.stop);

    watch.screen('shelf');
    final release = FrameWatch.hold('esim_banner_flight');
    watch.debugTimings([
      for (var i = 0; i < 4; i++) _frame(4, 30),
      for (var i = 0; i < 6; i++) _frame(3, 5),
    ]);
    release();
    // A quiet screen is not sent.
    watch.screen('account');
    watch.debugTimings([_frame(3, 4), _frame(20, 2)]);
    watch.flush();

    expect(analytics.events, hasLength(1));
    final (event, props) = analytics.events.single;
    expect(event, 'frames_dropped');
    expect(props['screen'], 'shelf');
    expect(props['frames'], 10);
    expect(props['slow'], 4);
    expect(props['bound'], 'raster');
    expect(props['during'], 'esim_banner_flight');
    expect(props['worst_raster_ms'], 30.0);
  });

  test('a single freeze is always sent', () {
    final analytics = _Recorded();
    final watch = FrameWatch(analytics, enabled: true)..start();
    addTearDown(watch.stop);
    watch.screen('checkout');
    watch.debugTimings([_frame(900, 5)]);
    watch.flush();
    expect(analytics.events.single.$2['frozen'], 1);
    expect(analytics.events.single.$2['bound'], 'build');
  });

  test('hold does nothing before start', () {
    final release = FrameWatch.hold('anything');
    release();
  });
}
