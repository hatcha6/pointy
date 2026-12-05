import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'analytics.dart';

/// Where frames drop on customers' phones, and what was moving then.
///
/// The engine hands over every frame's timings (how long the app took to
/// build it, how long the GPU thread to draw it). A frame over the screen's
/// budget (16.7 ms at 60 Hz, 8.3 ms at 120 Hz) is slow: the eye sees it as a
/// stutter. They are counted per screen, with the animations running at the
/// time ([FrameWatch.hold]: a page transition is named by itself), and sent
/// as `frames_dropped` when a screen dropped some in a stretch of
/// [window]. One `frame_summary` per session gives the baseline: how many
/// frames that phone drew in all. PostHog adds the phone itself to each
/// event ($device_model, $os_version, $app_version; $browser on the web),
/// so a dashboard breaks them down by hardware.
///
/// Release and profile builds only: a debug build's frames say nothing.
class FrameWatch extends NavigatorObserver {
  FrameWatch(
    this._analytics, {
    this.window = const Duration(seconds: 30),
    this.maxReports = 30,
    bool? enabled,
  }) : _enabled = enabled ?? !kDebugMode;

  final Analytics _analytics;

  /// How long frames are added up before a screen's are sent.
  final Duration window;

  /// The most `frames_dropped` one run of the app sends.
  final int maxReports;

  final bool _enabled;

  /// The one watch, for [hold]: set by [start].
  static FrameWatch? _current;

  String _screen = 'start';
  final _held = <String, int>{};
  final _tallies = <String, FrameTally>{};
  final _session = FrameTally();
  Stopwatch? _since;
  int _reports = 0;
  bool _summarised = false;
  AppLifecycleListener? _lifecycle;

  /// Starts listening to the engine's frame timings.
  void start() {
    if (!_enabled || _current == this) {
      return;
    }
    _current = this;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        flush();
        _summarise();
      },
    );
  }

  /// Names what runs on screen until the returned function is called, so
  /// the frames it drops say so: `FrameWatch.hold('esim_banner_flight')`.
  /// Nothing happens before [start] or in a debug build.
  static VoidCallback hold(String what) {
    final watch = _current;
    if (watch == null) {
      return _nothing;
    }
    watch._held[what] = (watch._held[what] ?? 0) + 1;
    var released = false;
    return () {
      if (released) {
        return;
      }
      released = true;
      final left = (watch._held[what] ?? 1) - 1;
      if (left <= 0) {
        watch._held.remove(what);
      } else {
        watch._held[what] = left;
      }
    };
  }

  static void _nothing() {}

  /// A page the navigator cannot see: the shell's tabs.
  void screen(String name) => _screen = name;

  // The navigator's pages: named like analytics names them, and their
  // transitions held while they run.

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _enter(route, 'push');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      _enter(previousRoute, 'pop');
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) {
      _enter(newRoute, 'push');
    }
  }

  void _enter(Route<dynamic> route, String how) {
    final name = switch (route.settings.arguments) {
      ScreenName(:final name) => name,
      _ => route.settings.name,
    };
    if (name != null && name.isNotEmpty && route is ModalRoute) {
      _screen = name;
    }
    if (route is TransitionRoute && _current == this) {
      final release = hold('transition_$how');
      final duration = how == 'pop'
          ? route.reverseTransitionDuration
          : route.transitionDuration;
      // A little past its end: its last frames are drawn after it.
      Future<void>.delayed(
        duration + const Duration(milliseconds: 100),
        release,
      );
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    final budget = frameBudget(
      WidgetsBinding
          .instance
          .platformDispatcher
          .views
          .firstOrNull
          ?.display
          .refreshRate,
    );
    final tally = _tallies.putIfAbsent(_screen, FrameTally.new);
    final held = _held.keys.toList();
    for (final timing in timings) {
      tally.add(timing, budget, held);
      _session.add(timing, budget, const []);
    }
    final since = _since ??= Stopwatch()..start();
    if (since.elapsed >= window) {
      flush();
    }
  }

  /// Sends what each screen dropped since the last time, and starts over.
  void flush() {
    _since = null;
    final budget = frameBudget(
      WidgetsBinding
          .instance
          .platformDispatcher
          .views
          .firstOrNull
          ?.display
          .refreshRate,
    );
    for (final MapEntry(key: screen, value: tally) in _tallies.entries) {
      if (tally.worthReporting && _reports < maxReports) {
        _reports++;
        _analytics.capture('frames_dropped', {
          'screen': screen,
          ...tally.properties(budget),
          ..._where(),
        });
      }
    }
    _tallies.clear();
  }

  /// Once per run, the first time the app is put away: every frame it drew.
  void _summarise() {
    if (_summarised || _session.frames == 0) {
      return;
    }
    _summarised = true;
    final budget = frameBudget(
      WidgetsBinding
          .instance
          .platformDispatcher
          .views
          .firstOrNull
          ?.display
          .refreshRate,
    );
    _analytics.capture('frame_summary', {
      ..._session.properties(budget),
      ..._where(),
    });
  }

  /// The screen it was drawn for: refresh rate, density and size.
  Map<String, Object> _where() {
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) {
      return const {};
    }
    final logical = view.physicalSize / view.devicePixelRatio;
    return {
      'refresh_hz': (view.display.refreshRate).round(),
      'pixel_ratio': double.parse(view.devicePixelRatio.toStringAsFixed(2)),
      'screen_width': logical.width.round(),
      'screen_height': logical.height.round(),
      'build_mode': kReleaseMode ? 'release' : 'profile',
    };
  }

  /// Stops listening (tests).
  @visibleForTesting
  void stop() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _lifecycle?.dispose();
    if (_current == this) {
      _current = null;
    }
  }

  /// Feeds timings as the engine would (tests).
  @visibleForTesting
  void debugTimings(List<FrameTiming> timings) => _onTimings(timings);
}

/// A frame's budget at [refreshRate] frames a second (60 when unknown).
Duration frameBudget(double? refreshRate) {
  final rate = refreshRate == null || refreshRate < 30 || refreshRate > 240
      ? 60.0
      : refreshRate;
  return Duration(microseconds: (1e6 / rate).round());
}

/// Frames added up: how many, how many slow (over the budget, on either
/// thread) or frozen (over [frozenAfter]), the worst of each thread, and
/// what was running when frames were slow.
class FrameTally {
  /// A frame this long is a freeze, not a stutter.
  static const frozenAfter = Duration(milliseconds: 700);

  int frames = 0;
  int slow = 0;
  int frozen = 0;
  Duration worstBuild = Duration.zero;
  Duration worstRaster = Duration.zero;
  Duration worstTotal = Duration.zero;

  /// Slow frames by what was held then.
  final held = <String, int>{};

  void add(FrameTiming timing, Duration budget, List<String> running) {
    frames++;
    final build = timing.buildDuration;
    final raster = timing.rasterDuration;
    final total = timing.totalSpan;
    if (build > worstBuild) {
      worstBuild = build;
    }
    if (raster > worstRaster) {
      worstRaster = raster;
    }
    if (total > worstTotal) {
      worstTotal = total;
    }
    if (build > budget || raster > budget) {
      slow++;
      for (final what in running) {
        held[what] = (held[what] ?? 0) + 1;
      }
    }
    if (total > frozenAfter) {
      frozen++;
    }
  }

  /// A few slow frames are noise; a freeze never is.
  bool get worthReporting => frozen > 0 || slow >= 3;

  Map<String, Object> properties(Duration budget) {
    final byHeld = held.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {
      'frames': frames,
      'slow': slow,
      'frozen': frozen,
      'slow_percent': frames == 0
          ? 0
          : double.parse((slow * 100 / frames).toStringAsFixed(1)),
      'budget_ms': _ms(budget),
      'worst_build_ms': _ms(worstBuild),
      'worst_raster_ms': _ms(worstRaster),
      'worst_frame_ms': _ms(worstTotal),
      // Which thread was the trouble: the app's own work (build) or the
      // drawing (raster: shadows, blurs, clips, images).
      'bound': worstRaster > worstBuild ? 'raster' : 'build',
      if (byHeld.isNotEmpty) 'during': byHeld.first.key,
      if (byHeld.isNotEmpty)
        'during_all': byHeld
            .take(5)
            .map((e) => '${e.key}:${e.value}')
            .join(','),
    };
  }

  static double _ms(Duration d) =>
      double.parse((d.inMicroseconds / 1000).toStringAsFixed(1));
}
