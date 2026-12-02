import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// How the art store downloads: as [HttpFileService], but a download that
/// does not start answering within [timeout], or goes [idleTimeout] without
/// a byte, fails instead of waiting for good.
///
/// The store runs a few downloads at a time and queues the rest. With no
/// limit, a handful stalled on weak mobile data held every slot for the
/// rest of the session, and no other logo on the shelf ever loaded. A failed
/// one is simply asked for again the next time it is shown.
class ArtFileService extends HttpFileService {
  ArtFileService({
    super.httpClient,
    this.timeout = const Duration(seconds: 20),
    this.idleTimeout = const Duration(seconds: 15),
    int concurrent = 6,
  }) {
    // Fewer at once on a slow line: each arrives sooner, and the tiles on
    // screen (asked first) are not sharing the line with ten others.
    concurrentFetches = concurrent;
  }

  final Duration timeout;
  final Duration idleTimeout;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final response = await super.get(url, headers: headers).timeout(timeout);
    return _WatchedResponse(response, idleTimeout);
  }
}

/// [inner] with a content stream that errors once it stalls for [idle].
///
/// A watchdog timer of its own, not `Stream.timeout`, which never delivers
/// under the widget tests' fake clock (see `RelayApi._read`).
class _WatchedResponse implements FileServiceResponse {
  _WatchedResponse(this.inner, this.idle);

  final FileServiceResponse inner;
  final Duration idle;

  @override
  late final Stream<List<int>> content = _watched();

  Stream<List<int>> _watched() {
    late final StreamController<List<int>> out;
    StreamSubscription<List<int>>? source;
    Timer? watchdog;
    void stalled() {
      out.addError(TimeoutException('the image download stalled', idle));
      unawaited(source?.cancel());
      unawaited(out.close());
    }

    void watch() {
      watchdog?.cancel();
      watchdog = Timer(idle, stalled);
    }

    out = StreamController<List<int>>(
      onListen: () {
        watch();
        source = inner.content.listen(
          (chunk) {
            watch();
            out.add(chunk);
          },
          onError: (Object error, StackTrace stack) {
            watchdog?.cancel();
            out.addError(error, stack);
          },
          onDone: () {
            watchdog?.cancel();
            unawaited(out.close());
          },
          cancelOnError: true,
        );
      },
      onPause: () {
        watchdog?.cancel();
        source?.pause();
      },
      onResume: () {
        watch();
        source?.resume();
      },
      onCancel: () {
        watchdog?.cancel();
        return source?.cancel();
      },
    );
    return out.stream;
  }

  @override
  int? get contentLength => inner.contentLength;

  @override
  int get statusCode => inner.statusCode;

  @override
  DateTime get validTill => inner.validTill;

  @override
  String? get eTag => inner.eTag;

  @override
  String get fileExtension => inner.fileExtension;
}
