import 'dart:async';

/// Gives up on a gateway page that started loading and never finished.
///
/// A web view reports a page that fails, not one that stalls: on weak
/// mobile data a bank's page could sit on its progress bar for good, with
/// no retry offered. [started] arms it for [limit]; [finished] (the page
/// loaded, or reported its own error) disarms it. Past [limit], [onStalled]
/// is called once, and the view offers to load the page again.
class PageLoadWatchdog {
  PageLoadWatchdog({
    required this.onStalled,
    this.limit = const Duration(seconds: 45),
  });

  final void Function() onStalled;
  final Duration limit;
  Timer? _timer;

  void started() {
    _timer?.cancel();
    _timer = Timer(limit, () {
      _timer = null;
      onStalled();
    });
  }

  void finished() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => finished();
}
