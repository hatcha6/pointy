import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../data/models/analytics_event.dart';
import '../data/repositories/analytics_repository.dart';
import '../data/services/api_session.dart';
import '../data/services/analytics_queue_storage.dart';
import 'result.dart';
import 'analytics_device_profile.dart';
import 'app_version.dart';

class AnalyticsEngine {
  AnalyticsEngine(
    this._sink, {
    AnalyticsQueueStorage? storage,
    DateTime Function()? clock,
    // Batched ingestion: events queue locally (persisted, so nothing is lost
    // across restarts) and ship every couple of minutes in as few requests as
    // possible — a busy till must not turn every action into backend traffic.
    this.flushInterval = const Duration(seconds: 120),
    this.maxBatchSize = 100,
    this.maxQueueSize = 2000,
    this.minImmediateFlushGap = const Duration(seconds: 30),
    this.frameTimingWindow = const Duration(seconds: 10),
    this.frameSummaryInterval = const Duration(minutes: 5),
    this.queuePersistInterval = const Duration(seconds: 2),
    this.errorRepeatWindow = const Duration(minutes: 1),
    this.initialFlushBackoff = const Duration(seconds: 30),
    this.maxFlushBackoff = const Duration(minutes: 30),
    this.maxRequestsPerWindow = 6,
    this.queueHealthInterval = const Duration(hours: 1),
    this.deviceProfileTimeout = const Duration(seconds: 5),
    void Function(String deviceId, String platform, String appVersion)?
    onIdentityResolved,
    String appVersion = kAppVersion,
    Future<AnalyticsDeviceProfile> Function()? deviceProfile,
    Duration Function()? uptime,
  }) : _onIdentityResolved = onIdentityResolved,
       _appVersion = appVersion,
       _deviceProfile = deviceProfile,
       _uptime = uptime ?? _processUptime,
       _storage = storage ?? defaultAnalyticsQueueStorage,
       _clock = clock ?? (() => DateTime.now().toUtc());

  final AnalyticsEventSink _sink;
  final void Function(String deviceId, String platform, String appVersion)?
  _onIdentityResolved;

  /// Not final: [start] replaces it with whatever the device profile resolves,
  /// so a build with no `POINTY_VERSION` define still names itself.
  String _appVersion;
  String _versionSource = kAppVersion.isEmpty ? 'unknown' : 'define';

  /// Reads the machine — version, RAM, CPU, screen. Injected because it uses
  /// `dart:io` and platform channels, neither of which belong in an engine that
  /// also runs on the web and is covered by plain unit tests.
  final Future<AnalyticsDeviceProfile> Function()? _deviceProfile;

  /// How long this process has been alive. Overridable so a test can state a
  /// startup time instead of racing one.
  final Duration Function() _uptime;

  final AnalyticsQueueStorage _storage;
  final DateTime Function() _clock;
  final Duration flushInterval;

  /// Events per ingest REQUEST (the backend accepts at most 100); a flush
  /// drains the whole queue in consecutive chunks of this size.
  final int maxBatchSize;
  final int maxQueueSize;

  /// How often the queue reports on itself.
  ///
  /// Telemetry about telemetry is dangerous here — a client's rejection loop
  /// once made the failure to store telemetry 50% of the stored telemetry — so
  /// this is one small event an hour and cannot be provoked into more. It earns
  /// that by being the only way to see the failure it describes: a till that
  /// cannot deliver looks, from an export, exactly like a till with nothing to
  /// say. One shop's busiest register was read as sending no frontend telemetry
  /// at all for a week; it was delivering steadily, three weeks behind, and
  /// every row it sent fell outside the export's window.
  ///
  /// It rides the front of the queue rather than the back, because delivery is
  /// newest-first: a backlogged device ships its own diagnosis before it ships
  /// its history.
  final Duration queueHealthInterval;

  /// How long [start] will wait for the device profile.
  ///
  /// It is read through platform channels, and a channel that never answers
  /// must cost a payload, not a launch. On expiry the launch is recorded with
  /// what is already known rather than not at all.
  final Duration deviceProfileTimeout;

  /// Error captures ask for an immediate flush; this caps how often that can
  /// short-circuit the batching (an error storm must not become a request
  /// storm).
  final Duration minImmediateFlushGap;

  /// How often the frames nobody noticed are reported, as one roll-up.
  ///
  /// The windows themselves are still measured every [frameTimingWindow]; this
  /// is only how often the quiet ones are *reported*. See [_emitFrameTimings]
  /// for why they stopped being reported one by one.
  final Duration frameSummaryInterval;

  /// Frame timing is the highest-volume telemetry stream. Instead of one event
  /// per engine callback (which floods ingestion on a busy till), raw frame
  /// counts accumulate and emit as a single sample per window. Aggregating —
  /// not sampling — keeps janky%/slow% ratios exact.
  final Duration frameTimingWindow;

  /// How long an identical error stays suppressed after the first is recorded.
  final Duration errorRepeatWindow;

  /// How long a queued event may sit unwritten. See [_schedulePersist].
  final Duration queuePersistInterval;

  /// How long to wait after a failed flush before trying again, doubling up to
  /// [maxFlushBackoff]. Without this the engine has no failure state at all:
  /// see [track], where a queue that cannot drain turns the "batch is full"
  /// trigger into one HTTP request per event, forever.
  final Duration initialFlushBackoff;
  final Duration maxFlushBackoff;

  /// How many ingest requests may be sent per [flushInterval], across every
  /// flush in that window.
  ///
  /// A flush used to drain the whole queue in back-to-back chunks; on
  /// 2026-08-17 a till doing that took accepted ingest from 5 to 2,123 requests
  /// a minute, and for four minutes the shop's own traffic queued behind it —
  /// product-list took 104 seconds and the till could not sell.
  ///
  /// Deliberately a window rather than a per-flush cap. A queue that cannot
  /// drain sits above [maxBatchSize], so `track` calls `flush` again on the
  /// very next event: a per-flush cap would just hand each of those a fresh
  /// budget and bound nothing.
  ///
  /// Sized so only a backlog ever meets it. At the default batch size that is
  /// 600 events per two minutes — well above a busy till, which produces a few
  /// hundred — while a 2,000-event backlog spreads over about four windows
  /// instead of arriving as twenty simultaneous requests.
  final int maxRequestsPerWindow;

  final List<AnalyticsEventDraft> _queue = [];
  Timer? _flushTimer;
  Future<void>? _startFuture;
  bool _isStarted = false;
  bool _isFlushing = false;
  DateTime? _lastImmediateFlushAt;
  int _consecutiveFlushFailures = 0;

  AnalyticsDeviceProfile _profile = AnalyticsDeviceProfile.unknown;

  // -- what the queue reports about itself, since the last health event -------
  DateTime? _lastQueueHealthAt;
  int _droppedSinceHealth = 0;
  int _uploadFailuresSinceHealth = 0;
  int _deliveredSinceHealth = 0;
  DateTime? _requestWindowStartedAt;
  int _requestsInWindow = 0;
  DateTime? _retryFlushAfter;
  bool _isCollecting = true;
  String? _installationId;
  String? _sessionId;
  String? _currentScreen;
  int? _currentUserId;

  /// One 60fps frame. Both phases of a frame have to fit inside this for the
  /// frame to land on time.
  static const int _frameBudgetMicros = 16667;

  /// Changes the queue has made since the last write, waiting on
  /// [_persistTimer]. See [_schedulePersist].
  /// One error repeating cannot be allowed to bury every other signal.
  ///
  /// A single client loop produced 1,999 identical errors in 118 seconds —
  /// 92% of every platform error in the field — and the interesting ones were
  /// somewhere underneath. The first of a kind is always recorded; identical
  /// repeats inside [errorRepeatWindow] are counted, not sent, and the count
  /// rides along on the next one that is.
  final Map<String, DateTime> _errorFirstSeen = <String, DateTime>{};
  int _repeatedErrorCount = 0;
  int _lastErrorBurst = 0;

  Timer? _persistTimer;
  final List<AnalyticsEventDraft> _pendingAppends = <AnalyticsEventDraft>[];
  final List<String> _pendingRemovals = <String>[];
  bool _needsTrim = false;

  bool get _hasPendingWrites =>
      _pendingAppends.isNotEmpty || _pendingRemovals.isNotEmpty || _needsTrim;

  // Frame timing accumulator, drained once per [frameTimingWindow].
  int _frameBuildMicros = 0;
  int _frameRasterMicros = 0;
  int _frameTotalMicros = 0;
  int _frameMaxTotalMicros = 0;
  int _frameMaxBuildMicros = 0;
  int _frameMaxRasterMicros = 0;
  int _frameSlowCount = 0;
  int _frameJankyCount = 0;
  int _frameDroppedCount = 0;
  int _frameCount = 0;
  DateTime? _frameWindowStartedAt;

  /// Every measured window, quiet ones included, kept per screen until the
  /// roll-up goes out. This is the denominator: without it "6,802 windows had
  /// jank" is a number with nothing to divide by.
  final Map<String, _FrameTotals> _frameTotals = {};
  DateTime? _frameSummaryStartedAt;

  int get pendingEventCount => _queue.length;

  /// The stable per-install identifier, once [start] has resolved it. Also sent
  /// on every API request (see PosApiSession.describeClient) so the backend can
  /// name the device behind a request it rejected.
  String? get installationId => _installationId;

  String get platformName => _platformName();

  /// The screen the app is on, for a caller that has to stamp it at the moment
  /// a run *starts* rather than when it is emitted.
  String? get currentScreen => _currentScreen;

  /// The version this launch is reporting, once [start] has resolved it.
  String get appVersion => _appVersion;

  /// Where [appVersion] came from: `define`, `package` or `unknown`.
  String get appVersionSource => _versionSource;

  Future<void> start() {
    if (_isStarted) {
      return Future<void>.value();
    }
    final inFlight = _startFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _start().catchError((Object _) {}).whenComplete(() {
      _startFuture = null;
    });
    _startFuture = future;
    return future;
  }

  Future<void> _start() async {
    // Started first and awaited last. Reading the machine goes through platform
    // channels and a file or two, and the queue's own disk work has no reason
    // to wait behind it.
    final profileFuture = _resolveDeviceProfile();

    // Bounded, and newest-first underneath: a till that has been unable to
    // deliver can hold far more than [maxQueueSize] on disk, and reading the
    // lot meant decoding every one of them at startup only to drop most.
    _queue
      ..clear()
      ..addAll(await _storage.loadEvents(limit: maxQueueSize));
    // Read before anything of this launch's own is queued, so it describes what
    // the device arrived holding rather than what it has said since.
    final backlogAtStart = _queue.length;
    // Make the table agree now rather than on the next `track`. Until this ran,
    // a device could carry weeks of history it would never deliver and never
    // discard — one till in the field was still shipping a day from three weeks
    // earlier when the export was taken.
    unawaited(_trimStoredEvents());
    final knownInstallationId = await _storage.loadInstallationId();
    final isFirstRun =
        knownInstallationId == null || knownInstallationId.isEmpty;
    _installationId = isFirstRun
        ? await _createInstallationId()
        : knownInstallationId;
    _sessionId = generateAnalyticsEventId();
    _isStarted = true;
    // Announced now with what is already known rather than after the profile:
    // a request made during startup should name its device even if reading the
    // machine turns out to be slow. Announced again below when the resolved
    // version differs, which costs one idempotent call.
    _onIdentityResolved?.call(
      _installationId ?? '',
      _platformName(),
      _appVersion,
    );
    _flushTimer = Timer.periodic(flushInterval, (_) {
      unawaited(_flushIfDue());
    });
    // Before `app.started`, so the very first thing a recovering device has to
    // say is how far behind it is. It covers the whole time the app was shut,
    // which no periodic tick can.
    await _recordQueueHealthIfDue(force: true, onlyWhenBacklogged: true);

    _applyDeviceProfile(await profileFuture);
    final profile = _profile;
    final previousVersion = await _rememberAppVersion();

    // Queued normally, then flushed explicitly: the startup flush must not
    // consume the immediate-flush budget error captures rely on.
    await trackUsage(
      AnalyticsEventName.appStarted,
      attributes: {
        'start_type': _startType(
          isFirstRun: isFirstRun,
          previousVersion: previousVersion,
        ),
        // Also a column, and repeated here on purpose: this is the one event
        // whose whole job is to describe the build and the machine, and it
        // should be readable without joining back to its own row.
        'app_version': _appVersion,
        'version_source': _versionSource,
        'platform': _platformName(),
        if (previousVersion != null &&
            previousVersion.isNotEmpty &&
            previousVersion != _appVersion)
          'previous_version': previousVersion,
        ...profile.attributes,
      },
      metrics: {
        // Process start to a running app with live telemetry. It covers the
        // preference repair, the key/value store and the queue read — the disk
        // work that actually makes a cold till slow in the morning — and it did
        // not exist at all before: `app.started` carried an empty payload, so
        // "the tills take forever to open" had no number attached to it.
        'duration_ms': _uptime().inMicroseconds / 1000,
        'backlog_at_start': backlogAtStart,
        ...profile.metrics,
      },
    );
    await flush();
  }

  /// Reads the machine, or gives up and lets the launch be recorded anyway.
  Future<AnalyticsDeviceProfile> _resolveDeviceProfile() async {
    final resolve = _deviceProfile;
    if (resolve == null) {
      return AnalyticsDeviceProfile.unknown;
    }
    try {
      return await resolve().timeout(deviceProfileTimeout);
    } catch (_) {
      // Anything at all: a channel that never answers, a plugin missing from a
      // build, a getter that throws on one platform. Telemetry is never the
      // reason a till fails to start.
      return AnalyticsDeviceProfile.unknown;
    }
  }

  void _applyDeviceProfile(AnalyticsDeviceProfile profile) {
    _profile = profile;
    if (profile.appVersion.isEmpty) {
      return;
    }
    _versionSource = profile.versionSource;
    if (profile.appVersion == _appVersion) {
      return;
    }
    _appVersion = profile.appVersion;
    _onIdentityResolved?.call(
      _installationId ?? '',
      _platformName(),
      _appVersion,
    );
  }

  /// Reads what this device reported last time, and records what it reports now.
  ///
  /// Written before `app.started` rather than after, so a launch that crashes
  /// between the two is still counted as having happened on this build. The
  /// cost of that ordering is that a crash loop reports one update and then
  /// ordinary starts, which is the right way round: an update that is crashing
  /// should be visible once, not once per attempt.
  Future<String?> _rememberAppVersion() async {
    try {
      final previous = await _storage.loadLastAppVersion();
      if (_appVersion.isNotEmpty && _appVersion != previous) {
        await _storage.saveLastAppVersion(_appVersion);
      }
      return previous;
    } on Exception {
      return null;
    }
  }

  /// Which kind of launch this is.
  ///
  /// There is no warm process start to report: when the app is merely resumed
  /// the engine is already running and no `app.started` is emitted at all, so
  /// every event that reaches here is a cold one. The axis that does vary — and
  /// that no export could see — is whether this is the first launch ever, the
  /// first after an update, or another ordinary morning. A shop was found
  /// running 0.5.2 while the tags had reached 0.5.9, and nothing in a week of
  /// telemetry marked the moment a till changed build.
  String _startType({
    required bool isFirstRun,
    required String? previousVersion,
  }) {
    if (isFirstRun) {
      return 'first_run';
    }
    if (previousVersion == null || previousVersion.isEmpty) {
      // Started before, but never recorded a version: this is the first launch
      // after the build that began recording one. Unknown is the truth, and
      // calling it an update would invent one for the whole fleet at once.
      return 'cold';
    }
    if (_appVersion.isNotEmpty && previousVersion != _appVersion) {
      return 'update';
    }
    return 'cold';
  }

  /// Turn collection on or off for this device.
  ///
  /// A price-checker kiosk renders instead of the auth gate, so it can never
  /// sign in and can never ship anything it records — every event it collects
  /// is queued forever. Left on, the queue saturates and (before the backoff
  /// below) each new event fired its own doomed request. A device that
  /// structurally cannot deliver telemetry should not gather it.
  Future<void> setCollectionEnabled(bool enabled) async {
    if (_isCollecting == enabled) {
      return;
    }
    _isCollecting = enabled;
    if (enabled) {
      return;
    }
    _flushTimer?.cancel();
    _flushTimer = null;
    _queue.clear();
    _resetFrameAccumulator();
    _frameTotals.clear();
    _frameSummaryStartedAt = null;
    try {
      await _storage.clearEvents();
    } on Exception {
      return;
    }
  }

  bool get isCollecting => _isCollecting;

  /// Throw away everything this device has recorded but not yet delivered.
  ///
  /// Only for the "clear the history" action in settings. Without it the server
  /// sweep is followed seconds later by this device flushing its own backlog
  /// into the table it just emptied — and a till that has been unable to
  /// deliver can be holding weeks of it. Collection stays on; this discards the
  /// past, it does not stop the future.
  ///
  /// Reaches this device only. Every other till keeps its own queue, so a
  /// purged table refills a little from them and that is expected.
  Future<void> discardPendingEvents() async {
    _queue.clear();
    try {
      await _storage.clearEvents();
    } on Exception catch (error) {
      debugPrint('Analytics queue clear failed: $error');
    }
  }

  void setCurrentUser(int? userId) {
    // Also the flush gate: [flush] holds everything until this is non-null, so
    // nothing is POSTed before sign-in. The backlog ships on the first flush
    // after login — see PointyAppDependencies.handleAuthChanged.
    _currentUserId = userId;
    // Credentials just changed, so whatever was rejecting us may no longer be:
    // start the next attempt from a clean slate rather than serving out a
    // backoff earned by the previous identity.
    _recordFlushSuccess();
  }

  void setCurrentScreen(String? screenName) {
    if (_currentScreen == screenName) {
      return;
    }
    // Close the open frame window first, billed to the outgoing screen. A batch carries whichever screen was
    // current when it was *emitted*, so without this a 10-second window that
    // spans a navigation is billed entirely to the screen the user landed on —
    // which quietly charges every destination for the cost of arriving at it.
    _emitFrameTimings(screen: _currentScreen);
    _currentScreen = screenName;
  }

  Future<void> trackUsage(
    AnalyticsEventName name, {
    AnalyticsEventSeverity severity = AnalyticsEventSeverity.info,
    Map<String, Object?> attributes = const {},
    Map<String, num> metrics = const {},
    String? entityType,
    String? entityId,
    bool flushImmediately = false,
  }) {
    return track(
      AnalyticsEventDraft.usage(
        name,
        severity: severity,
        attributes: attributes,
        metrics: metrics,
        entityType: entityType,
        entityId: entityId,
        occurredAt: _clock(),
      ),
      flushImmediately: flushImmediately,
    );
  }

  Future<void> trackPerformance({
    required String name,
    required Duration duration,
    AnalyticsEventSeverity severity = AnalyticsEventSeverity.info,
    Map<String, Object?> attributes = const {},
    Map<String, num> metrics = const {},
    String? entityType,
    String? entityId,
    bool flushImmediately = false,
  }) {
    return track(
      AnalyticsEventDraft.performance(
        name: name,
        duration: duration,
        severity: severity,
        attributes: attributes,
        metrics: metrics,
        entityType: entityType,
        entityId: entityId,
        occurredAt: _clock(),
      ),
      flushImmediately: flushImmediately,
    );
  }

  Future<void> trackInteraction({
    required String action,
    String target = 'app',
    AnalyticsEventSeverity severity = AnalyticsEventSeverity.debug,
    Map<String, Object?> attributes = const {},
    Map<String, num> metrics = const {},
    bool flushImmediately = false,
  }) {
    return trackUsage(
      AnalyticsEventName.frontendInteraction,
      severity: severity,
      attributes: {'action': action, 'target': target, ...attributes},
      metrics: metrics,
      flushImmediately: flushImmediately,
    );
  }

  Future<T> measure<T>(
    String operationName,
    Future<T> Function() operation, {
    Map<String, Object?> attributes = const {},
    Map<String, num> metrics = const {},
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      final result = await operation();
      stopwatch.stop();
      unawaited(
        trackPerformance(
          name: analyticsEventNameToJson(AnalyticsEventName.frontendOperation),
          duration: stopwatch.elapsed,
          attributes: {'operation': operationName, ...attributes},
          metrics: metrics,
        ),
      );
      return result;
    } on Exception catch (exception) {
      stopwatch.stop();
      unawaited(
        trackPerformance(
          name: analyticsEventNameToJson(AnalyticsEventName.frontendOperation),
          duration: stopwatch.elapsed,
          severity: AnalyticsEventSeverity.error,
          attributes: {
            'operation': operationName,
            'error_message': _truncate(exception.toString(), 512),
            ...attributes,
          },
          metrics: metrics,
          flushImmediately: true,
        ),
      );
      rethrow;
    }
  }

  T measureSync<T>(
    String operationName,
    T Function() operation, {
    Map<String, Object?> attributes = const {},
    Map<String, num> metrics = const {},
  }) {
    final stopwatch = Stopwatch()..start();
    try {
      final result = operation();
      stopwatch.stop();
      unawaited(
        trackPerformance(
          name: analyticsEventNameToJson(AnalyticsEventName.frontendOperation),
          duration: stopwatch.elapsed,
          attributes: {'operation': operationName, ...attributes},
          metrics: metrics,
        ),
      );
      return result;
    } on Exception catch (exception) {
      stopwatch.stop();
      unawaited(
        trackPerformance(
          name: analyticsEventNameToJson(AnalyticsEventName.frontendOperation),
          duration: stopwatch.elapsed,
          severity: AnalyticsEventSeverity.error,
          attributes: {
            'operation': operationName,
            'error_message': _truncate(exception.toString(), 512),
            ...attributes,
          },
          metrics: metrics,
          flushImmediately: true,
        ),
      );
      rethrow;
    }
  }

  void recordApiRequest(ApiRequestPerformance performance) {
    final statusCode = performance.statusCode;
    final metrics = <String, num>{
      'request_size_bytes': performance.requestSizeBytes,
      'response_size_bytes': performance.responseSizeBytes,
    };
    if (statusCode != null) {
      metrics['status_code'] = statusCode;
    }
    final severity = _performanceSeverity(
      duration: performance.duration,
      statusCode: statusCode,
      failed: performance.failed,
    );
    unawaited(
      trackPerformance(
        name: analyticsEventNameToJson(AnalyticsEventName.frontendHttpRequest),
        duration: performance.duration,
        severity: severity,
        attributes: {
          'method': performance.method,
          'path': performance.path,
          if (performance.traceId.isNotEmpty) 'trace_id': performance.traceId,
          'status_family': statusCode == null
              ? 'network_error'
              : '${statusCode ~/ 100}xx',
          if (performance.errorMessage.isNotEmpty)
            'error_message': _truncate(performance.errorMessage, 512),
        },
        metrics: metrics,
      ),
    );
  }

  void recordFrameTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) {
      return;
    }

    for (final timing in timings) {
      final total = timing.totalSpan.inMicroseconds;
      _frameBuildMicros += timing.buildDuration.inMicroseconds;
      _frameRasterMicros += timing.rasterDuration.inMicroseconds;
      _frameTotalMicros += total;
      if (total > _frameMaxTotalMicros) {
        _frameMaxTotalMicros = total;
      }
      final build = timing.buildDuration.inMicroseconds;
      final raster = timing.rasterDuration.inMicroseconds;
      if (build > _frameMaxBuildMicros) {
        _frameMaxBuildMicros = build;
      }
      if (raster > _frameMaxRasterMicros) {
        _frameMaxRasterMicros = raster;
      }
      if (total > 16000) {
        _frameSlowCount += 1;
      }
      if (total > 32000) {
        _frameJankyCount += 1;
      }
      // The one that means "the user saw a stutter". slow/janky above are
      // measured on totalSpan, which runs vsync -> raster-finish and so
      // includes queueing: a pipelined 60fps app clears 16ms on totalSpan
      // routinely without dropping anything, and a frame still in flight when
      // the machine sleeps reports the length of the nap. A frame is only
      // genuinely late when the work itself overran the budget, so measure the
      // phases. Kept alongside the old counters rather than replacing them, so
      // history stays comparable.
      if (build > _frameBudgetMicros || raster > _frameBudgetMicros) {
        _frameDroppedCount += 1;
      }
      _frameCount += 1;
    }

    final now = _clock();
    _frameWindowStartedAt ??= now;
    if (now.difference(_frameWindowStartedAt!) >= frameTimingWindow) {
      _emitFrameTimings();
    }
  }

  /// Emit the accumulated frame stats as one sample, then reset the window.
  /// The counts are summed across every callback in the window, so the derived
  /// janky/slow ratios are identical to reporting each callback separately —
  /// only the request count drops.
  /// Closes the open window: always counted, reported only when it says
  /// something.
  ///
  /// 41,381 of these rows arrived in one field week and **34,579 of them —
  /// 83.6% — described frames nobody could have noticed**: zero janky, zero
  /// dropped. They were the second-largest stream in the corpus and the whole
  /// of their content was "the app rendered normally". A window is reported
  /// individually when a frame was actually late; the rest are folded into
  /// [_frameTotals] and leave as one roll-up per screen per
  /// [frameSummaryInterval].
  ///
  /// The roll-up is not a nicety. Dropping the quiet windows and keeping only
  /// the bad ones would leave a jank *rate* with no denominator, and every
  /// comparison between two tills or two releases would silently become a
  /// comparison of how busy they were. So every window is counted whether or
  /// not it is reported.
  void _emitFrameTimings({String? screen}) {
    screen ??= _currentScreen;
    final frameCount = _frameCount;
    if (frameCount == 0) {
      return;
    }
    final buildMicros = _frameBuildMicros;
    final rasterMicros = _frameRasterMicros;
    final totalMicros = _frameTotalMicros;
    final maxTotalMicros = _frameMaxTotalMicros;
    final maxBuildMicros = _frameMaxBuildMicros;
    final maxRasterMicros = _frameMaxRasterMicros;
    final slowFrames = _frameSlowCount;
    final jankyFrames = _frameJankyCount;
    final droppedFrames = _frameDroppedCount;
    final windowStartedAt = _frameWindowStartedAt;
    _resetFrameAccumulator();

    final screenKey = screen ?? '';
    final totals = _frameTotals.putIfAbsent(screenKey, _FrameTotals.new)
      ..absorb(
        frames: frameCount,
        buildMicros: buildMicros,
        rasterMicros: rasterMicros,
        totalMicros: totalMicros,
        maxTotalMicros: maxTotalMicros,
        maxBuildMicros: maxBuildMicros,
        maxRasterMicros: maxRasterMicros,
        slowFrames: slowFrames,
        jankyFrames: jankyFrames,
        droppedFrames: droppedFrames,
      );

    // The two counters mean different things and both have to be able to raise
    // a window: `dropped` is the one that means a person saw a stutter, and
    // `janky` catches a long frame that the phase-level test forgives.
    final noticeable = droppedFrames > 0 || jankyFrames > 0;
    // Classified before the roll-up can go out, not after: flushing hands the
    // totals away, and an increment applied to them afterwards would be
    // counted nowhere.
    if (noticeable) {
      totals.reported += 1;
    } else {
      totals.suppressed += 1;
    }

    final now = _clock();
    _frameSummaryStartedAt ??= windowStartedAt ?? now;
    if (now.difference(_frameSummaryStartedAt!) >= frameSummaryInterval) {
      flushFrameSummaries();
    }

    if (!noticeable) {
      return;
    }

    unawaited(
      trackPerformance(
        name: analyticsEventNameToJson(AnalyticsEventName.frontendFrameTiming),
        duration: Duration(microseconds: maxTotalMicros),
        severity: droppedFrames > 0
            ? AnalyticsEventSeverity.warning
            : AnalyticsEventSeverity.info,
        attributes: {
          'sample': 'frame_timing_batch',
          // Stamped here rather than left to _enrich: emission is async, so by
          // the time the enricher reads _currentScreen the navigation that
          // triggered this flush has already happened, and the batch would be
          // billed to the screen the user just arrived at.
          if (screen != null && screen.isNotEmpty) 'screen': screen,
          ..._rendererAttributes(),
        },
        metrics: {
          'frame_count': frameCount,
          'average_build_ms': buildMicros / frameCount / 1000,
          'average_raster_ms': rasterMicros / frameCount / 1000,
          'average_total_ms': totalMicros / frameCount / 1000,
          'max_total_ms': maxTotalMicros / 1000,
          // Separating the maxima is what tells a real freeze from a sleeping
          // laptop: a genuine stall shows up in build or raster, while a
          // suspended window shows a huge total against ordinary phases.
          'max_build_ms': maxBuildMicros / 1000,
          'max_raster_ms': maxRasterMicros / 1000,
          'slow_frame_count': slowFrames,
          'janky_frame_count': jankyFrames,
          'dropped_frame_count': droppedFrames,
        },
      ),
    );
  }

  /// How this launch draws, stamped on every frame row.
  ///
  /// The launch event already says it, but frame rows are what get analysed,
  /// and a slow raster reads differently on a CPU-drawn till: without the
  /// field every frame query would have to join back to `app.started`.
  Map<String, Object?> _rendererAttributes() {
    final renderer = _profile.attributes['renderer'];
    return renderer == null ? const {} : {'renderer': renderer};
  }

  /// Emits one roll-up per screen and starts the next period.
  ///
  /// Called on the interval, and at every point where the accumulated windows
  /// would otherwise be lost: leaving the foreground, turning collection off,
  /// teardown. A period that measured nothing emits nothing.
  void flushFrameSummaries() {
    final periodStartedAt = _frameSummaryStartedAt;
    _frameSummaryStartedAt = null;
    if (_frameTotals.isEmpty) {
      return;
    }
    final entries = Map<String, _FrameTotals>.from(_frameTotals);
    _frameTotals.clear();
    final now = _clock();
    final period = periodStartedAt == null
        ? Duration.zero
        : now.difference(periodStartedAt);

    for (final entry in entries.entries) {
      final totals = entry.value;
      if (totals.frames == 0) {
        continue;
      }
      unawaited(
        trackPerformance(
          name: analyticsEventNameToJson(
            AnalyticsEventName.frontendFrameSummary,
          ),
          duration: period,
          severity: totals.droppedFrames > 0
              ? AnalyticsEventSeverity.warning
              : AnalyticsEventSeverity.info,
          attributes: {
            'sample': 'frame_summary',
            if (entry.key.isNotEmpty) 'screen': entry.key,
            ..._rendererAttributes(),
          },
          metrics: {
            // The denominator, in both the units anyone divides by.
            'window_count': totals.windows,
            'frame_count': totals.frames,
            // How many of those windows were worth a row of their own, and how
            // many this event stands in for. Reading the corpus without these
            // would over-count jank: the reported windows appear twice, once
            // here and once as themselves.
            'reported_window_count': totals.reported,
            'suppressed_window_count': totals.suppressed,
            'slow_frame_count': totals.slowFrames,
            'janky_frame_count': totals.jankyFrames,
            'dropped_frame_count': totals.droppedFrames,
            // Frame-weighted, not window-averaged: a window with 400 frames
            // and one with 3 are not two equal opinions about how fast this
            // screen renders.
            'average_build_ms': totals.buildMicros / totals.frames / 1000,
            'average_raster_ms': totals.rasterMicros / totals.frames / 1000,
            'average_total_ms': totals.totalMicros / totals.frames / 1000,
            'max_total_ms': totals.maxTotalMicros / 1000,
            'max_build_ms': totals.maxBuildMicros / 1000,
            'max_raster_ms': totals.maxRasterMicros / 1000,
          },
        ),
      );
    }
  }

  void _resetFrameAccumulator() {
    _frameBuildMicros = 0;
    _frameRasterMicros = 0;
    _frameTotalMicros = 0;
    _frameMaxTotalMicros = 0;
    _frameMaxBuildMicros = 0;
    _frameMaxRasterMicros = 0;
    _frameSlowCount = 0;
    _frameJankyCount = 0;
    _frameDroppedCount = 0;
    _frameCount = 0;
    _frameWindowStartedAt = null;
  }

  Future<void> track(
    AnalyticsEventDraft event, {
    bool flushImmediately = false,
  }) async {
    try {
      if (!_isCollecting) {
        return;
      }
      await _ensureStarted();
      final enrichedEvent = _enrich(event);
      _queue.add(enrichedEvent);
      _pendingAppends.add(enrichedEvent);
      _trimQueue();
      _schedulePersist();
      // Only ship early while shipping is actually working. A queue that cannot
      // drain sits permanently above maxBatchSize, so without this guard the
      // "batch is full" trigger fires on EVERY event and the batching guarantee
      // inverts into one request per event — 5.1M of them in the field, at a
      // flat rate around the clock, with no backoff and a persisted queue that
      // survived restarts. While a flush is failing, only the timer retries,
      // and only once the backoff has expired.
      if (_isFlushBackedOff()) {
        return;
      }
      if (_queue.length >= maxBatchSize) {
        await flush();
      } else if (flushImmediately && _allowImmediateFlush()) {
        await flush();
      }
    } on Exception {
      return;
    }
  }

  /// The timer's retry, which respects the backoff. [flush] itself does not:
  /// an explicit caller (the post-login backlog, teardown) has new information
  /// and should not be made to wait behind a failure that predates it.
  Future<void> _flushIfDue() async {
    // Before the backoff gate, deliberately. A device that cannot upload is
    // exactly the device whose queue is worth describing, and putting this
    // after the early return would silence it in the only case that matters.
    await _recordQueueHealthIfDue();
    if (_isFlushBackedOff()) {
      return;
    }
    await flush();
  }

  /// One row an hour saying how far behind this device is.
  ///
  /// Recorded, not sent: it joins the queue like anything else and ships on the
  /// next successful flush. That is the point — it survives the trim (which
  /// keeps the newest) and leads the batch (which sends newest first), so the
  /// first thing a recovering device delivers is the account of why it was
  /// quiet.
  Future<void> _recordQueueHealthIfDue({
    bool force = false,
    bool onlyWhenBacklogged = false,
  }) async {
    if (!_isCollecting) {
      return;
    }
    final now = _clock();
    final last = _lastQueueHealthAt;
    if (!force && last != null && now.difference(last) < queueHealthInterval) {
      return;
    }
    if (onlyWhenBacklogged && (await _storage.readHealth()).depth == 0) {
      // Nothing to report, and an empty queue at startup is the ordinary case.
      // The hourly tick gives the positive heartbeat within the hour anyway;
      // the reason to speak at startup is a backlog built up while the app was
      // shut, which no tick can have been running to see.
      return;
    }
    _lastQueueHealthAt = now;
    // Snapshot rather than zero afterwards: the startup trim runs unawaited and
    // a flush can land mid-await, so assigning 0 at the end would silently
    // discard whatever was counted while this row was being written.
    final dropped = _droppedSinceHealth;
    final failures = _uploadFailuresSinceHealth;
    final delivered = _deliveredSinceHealth;
    try {
      final health = await _storage.readHealth();
      final oldestAt = health.oldestEventAt;
      await trackPerformance(
        name: analyticsEventNameToJson(AnalyticsEventName.telemetryQueueHealth),
        duration: Duration.zero,
        severity: AnalyticsEventSeverity.info,
        metrics: {
          'queue_depth': health.depth,
          // The number the whole event exists for. Three weeks here is a till
          // whose telemetry is real and whose dates are a lie about when.
          'oldest_event_age_s': oldestAt == null
              ? 0
              : now.difference(oldestAt).inSeconds,
          'dropped_since_last': dropped,
          'upload_failures_since_last': failures,
          'delivered_since_last': delivered,
        },
      );
    } on Exception {
      // Telemetry about telemetry must never be the reason a till stops
      // recording sales. A failed read is simply a missed hour.
      return;
    } finally {
      _droppedSinceHealth -= dropped;
      _uploadFailuresSinceHealth -= failures;
      _deliveredSinceHealth -= delivered;
    }
  }

  /// Takes one of this window's request slots, or reports that none is left.
  bool _claimRequestSlot() {
    if (maxRequestsPerWindow <= 0) {
      return true;
    }
    final now = _clock();
    final startedAt = _requestWindowStartedAt;
    if (startedAt == null || now.difference(startedAt) >= flushInterval) {
      _requestWindowStartedAt = now;
      _requestsInWindow = 0;
    }
    if (_requestsInWindow >= maxRequestsPerWindow) {
      return false;
    }
    _requestsInWindow += 1;
    return true;
  }

  bool _isFlushBackedOff() {
    final retryAfter = _retryFlushAfter;
    return retryAfter != null && _clock().isBefore(retryAfter);
  }

  void _recordFlushFailure() {
    _consecutiveFlushFailures += 1;
    var delay = initialFlushBackoff * (1 << (_consecutiveFlushFailures - 1));
    if (delay > maxFlushBackoff) {
      delay = maxFlushBackoff;
    }
    _retryFlushAfter = _clock().add(delay);
  }

  void _recordFlushSuccess() {
    _consecutiveFlushFailures = 0;
    _retryFlushAfter = null;
  }

  Future<void> captureFlutterError(FlutterErrorDetails details) {
    return captureError(
      details.exception,
      details.stack,
      name: AnalyticsEventName.appFlutterError,
      severity: AnalyticsEventSeverity.error,
      attributes: {
        'library': details.library,
        'context': details.context?.toDescription(),
      },
    );
  }

  Future<void> captureError(
    Object error,
    StackTrace? stackTrace, {
    AnalyticsEventName name = AnalyticsEventName.appPlatformError,
    AnalyticsEventSeverity severity = AnalyticsEventSeverity.error,
    Map<String, Object?> attributes = const {},
  }) {
    final message = _truncate(error.toString(), 1024);
    final suppressed = _countRepeatedError('${name.name}|$message');
    if (suppressed > 0) {
      return Future<void>.value();
    }
    return track(
      AnalyticsEventDraft.error(
        name,
        severity: severity,
        attributes: {
          ...attributes,
          'message': message,
          if (_lastErrorBurst > 0) 'suppressed_since_last': _lastErrorBurst,
          if (stackTrace != null)
            'stack': _truncate(stackTrace.toString(), 4096),
        },
        occurredAt: _clock(),
      ),
      flushImmediately: true,
    );
  }

  /// Returns how many identical errors have been swallowed, or 0 to record.
  int _countRepeatedError(String signature) {
    final now = _clock();
    final firstSeen = _errorFirstSeen[signature];
    if (firstSeen != null && now.difference(firstSeen) < errorRepeatWindow) {
      _repeatedErrorCount += 1;
      return _repeatedErrorCount;
    }
    // Window opened or expired: this one is recorded, and it carries however
    // many its predecessor swallowed so the volume is never simply lost.
    _errorFirstSeen[signature] = now;
    _lastErrorBurst = _repeatedErrorCount;
    _repeatedErrorCount = 0;
    if (_errorFirstSeen.length > 64) {
      // A client throwing 64 distinct errors has bigger problems than a tidy
      // map; drop the oldest rather than grow without bound.
      final oldest = _errorFirstSeen.entries.reduce(
        (a, b) => a.value.isBefore(b.value) ? a : b,
      );
      _errorFirstSeen.remove(oldest.key);
    }
    return 0;
  }

  Future<void> flush() async {
    try {
      if (!_isCollecting) {
        return;
      }
      await _ensureStarted();
      // Never POST before sign-in. The ingest endpoint requires an
      // authenticated user, so a pre-auth flush only produces 401s — in the
      // field these were ~4 of every 5 ingest calls. Events stay queued (and
      // persisted across restarts) and ship on the first flush after login.
      if (_currentUserId == null) {
        return;
      }
      if (_isFlushing || _queue.isEmpty) {
        return;
      }
      _isFlushing = true;
      // Get anything still only in memory onto disk before trying to send it,
      // so a crash mid-flush replays it rather than losing it. Delivered events
      // are deleted per batch below.
      await flushPendingWrites();
      // Ship what is collected in chunks (the backend caps each request),
      // bounded per flush so a large backlog is paced across ticks rather than
      // fired at the server all at once; stop at the first failure so a down
      // backend gets one attempt per cycle, not a hammering.
      var madeProgress = false;
      while (_queue.isNotEmpty) {
        if (!_claimRequestSlot()) {
          break;
        }
        // The NEWEST first, not the oldest. The queue is chronological, so a
        // backlog's head is its stalest end — and delivering that first is how
        // a device spends its whole send budget on three-week-old telemetry
        // while today's sits behind it, forever. Today's data is the data worth
        // having; history is what the trim is allowed to lose.
        final batch = _queue
            .skip(
              _queue.length > maxBatchSize ? _queue.length - maxBatchSize : 0,
            )
            .toList(growable: false);
        final result = await _sink.ingestEvents(batch);
        if (result is! Ok<AnalyticsIngestResult>) {
          _uploadFailuresSinceHealth += 1;
          _recordFlushFailure();
          break;
        }
        _recordFlushSuccess();
        _deliveredSinceHealth += batch.length;
        madeProgress = true;
        final submittedIds = batch.map((event) => event.clientEventId).toSet();
        _queue.removeWhere(
          (event) => submittedIds.contains(event.clientEventId),
        );
        // Delete what was delivered now rather than at the end: a crash between
        // here and the next batch would otherwise resend it. (A resend is safe
        // — the backend deduplicates on clientEventId — but pointless.)
        _pendingRemovals.addAll(submittedIds);
        await flushPendingWrites();
      }
      if (!madeProgress && _hasPendingWrites) {
        await flushPendingWrites();
      }
    } on Exception {
      return;
    } finally {
      _isFlushing = false;
    }
  }

  void dispose() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _persistTimer?.cancel();
    _persistTimer = null;
    // Fold the open frame-timing window into the queue so its ~last window
    // isn't lost (the queue is persisted, so it survives even if this flush
    // can't finish during teardown), then the roll-up the quiet windows are
    // waiting in — otherwise a shift's worth of denominator dies with the app.
    _emitFrameTimings();
    flushFrameSummaries();
    if (_isStarted) {
      unawaited(flush());
    } else if (_hasPendingWrites) {
      unawaited(flushPendingWrites());
    }
  }

  bool _allowImmediateFlush() {
    final last = _lastImmediateFlushAt;
    final now = _clock();
    if (last != null && now.difference(last) < minImmediateFlushGap) {
      return false;
    }
    _lastImmediateFlushAt = now;
    return true;
  }

  Future<void> _ensureStarted() async {
    if (_isStarted) {
      return;
    }
    await start();
  }

  AnalyticsEventDraft _enrich(AnalyticsEventDraft event) {
    final contextAttributes = <String, Object?>{
      if (_currentUserId != null) 'user_id': _currentUserId,
      if (_currentScreen != null && _currentScreen!.isNotEmpty)
        'screen': _currentScreen,
    };
    return event.copyWith(
      sessionId: event.sessionId ?? _sessionId,
      installationId: event.installationId ?? _installationId,
      deviceId: event.deviceId ?? _installationId,
      platform: event.platform ?? _platformName(),
      appVersion:
          event.appVersion ?? (_appVersion.isEmpty ? null : _appVersion),
      attributes: {...contextAttributes, ...event.attributes},
    );
  }

  Future<String> _createInstallationId() async {
    final installationId = generateAnalyticsEventId();
    await _storage.saveInstallationId(installationId);
    return installationId;
  }

  /// Arranges for the queue's pending changes to reach disk, soon.
  ///
  /// Persisting inside `track` used to rewrite the *entire* queue — up to
  /// [maxQueueSize] events re-encoded and fsync'd — once per event. Now the
  /// queue is a table, so a write is an insert of what actually arrived and a
  /// delete of what actually left; coalescing them on a short timer means a
  /// burst still costs one commit rather than one each.
  ///
  /// The queue is telemetry, so trading up to [queuePersistInterval] of it
  /// against a power cut is a good deal — and every point where losing it would
  /// matter (a flush, teardown, going to the background) writes synchronously.
  void _schedulePersist() {
    if (_persistTimer != null) {
      return;
    }
    _persistTimer = Timer(queuePersistInterval, () {
      _persistTimer = null;
      unawaited(flushPendingWrites());
    });
  }

  /// Writes everything the queue has accumulated since the last write.
  ///
  /// Order matters: append before trimming, so a burst that overflowed the cap
  /// is trimmed by the same rule on disk as in memory rather than leaving the
  /// table holding events the queue has already dropped.
  Future<void> flushPendingWrites() async {
    _persistTimer?.cancel();
    _persistTimer = null;

    final appends = _pendingAppends.toList(growable: false);
    _pendingAppends.clear();
    final removals = _pendingRemovals.toList(growable: false);
    _pendingRemovals.clear();
    final trim = _needsTrim;
    _needsTrim = false;

    try {
      if (appends.isNotEmpty) {
        await _storage.appendEvents(appends);
      }
      if (removals.isNotEmpty) {
        await _storage.removeEvents(removals);
      }
      if (trim) {
        _droppedSinceHealth += await _storage.trimToMostRecent(maxQueueSize);
      }
    } catch (error, stackTrace) {
      // Local storage is best-effort: telemetry that cannot be written is
      // dropped rather than retried forever or allowed to fail the caller.
      // Losing it costs a report; blocking on it costs the shop.
      debugPrint('Analytics queue write failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Applies [maxQueueSize] to the table itself, independently of what is in
  /// memory. Best-effort: a queue that cannot be trimmed is not a reason to
  /// fail startup.
  Future<void> _trimStoredEvents() async {
    try {
      _droppedSinceHealth += await _storage.trimToMostRecent(maxQueueSize);
    } catch (error) {
      debugPrint('Analytics queue trim failed: $error');
    }
  }

  void _trimQueue() {
    if (_queue.length <= maxQueueSize) {
      return;
    }
    _queue.removeRange(0, _queue.length - maxQueueSize);
    // The table has to shed the same events; without this it keeps growing
    // past the cap the in-memory queue enforces.
    _needsTrim = true;
  }

  String _platformName() {
    if (kIsWeb) {
      return 'flutter-web';
    }
    return 'flutter-${defaultTargetPlatform.name}';
  }

  String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) {
      return value;
    }
    return value.substring(0, maxLength);
  }

  AnalyticsEventSeverity _performanceSeverity({
    required Duration duration,
    required int? statusCode,
    required bool failed,
  }) {
    if (statusCode != null && statusCode >= 500) {
      return AnalyticsEventSeverity.error;
    }
    if (failed || duration.inMilliseconds >= 750) {
      return AnalyticsEventSeverity.warning;
    }
    return AnalyticsEventSeverity.info;
  }
}

/// How long this process has been alive, for the launch event's duration.
Duration _processUptime() => kProcessUptime.elapsed;

/// Every frame window measured in one roll-up period, for one screen.
class _FrameTotals {
  int windows = 0;
  int reported = 0;
  int suppressed = 0;
  int frames = 0;
  int buildMicros = 0;
  int rasterMicros = 0;
  int totalMicros = 0;
  int maxTotalMicros = 0;
  int maxBuildMicros = 0;
  int maxRasterMicros = 0;
  int slowFrames = 0;
  int jankyFrames = 0;
  int droppedFrames = 0;

  void absorb({
    required int frames,
    required int buildMicros,
    required int rasterMicros,
    required int totalMicros,
    required int maxTotalMicros,
    required int maxBuildMicros,
    required int maxRasterMicros,
    required int slowFrames,
    required int jankyFrames,
    required int droppedFrames,
  }) {
    windows += 1;
    this.frames += frames;
    this.buildMicros += buildMicros;
    this.rasterMicros += rasterMicros;
    this.totalMicros += totalMicros;
    this.slowFrames += slowFrames;
    this.jankyFrames += jankyFrames;
    this.droppedFrames += droppedFrames;
    if (maxTotalMicros > this.maxTotalMicros) {
      this.maxTotalMicros = maxTotalMicros;
    }
    if (maxBuildMicros > this.maxBuildMicros) {
      this.maxBuildMicros = maxBuildMicros;
    }
    if (maxRasterMicros > this.maxRasterMicros) {
      this.maxRasterMicros = maxRasterMicros;
    }
  }
}
