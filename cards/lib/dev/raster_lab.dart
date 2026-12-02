// Dev-only (safe to delete): the preview harness's `?screen=raster-lab`.
//
// Shows one drawing at a time, each for the first time and alone, a second
// and a half apart, then all of them again, and with `&perf=post` logs
// `M <name> <vsync>` for the frame each first appears in. The frame times
// (`FT`) of those frames say what each costs to draw the first time and the
// next, on a phone whose browser draws on one thread.
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class RasterLab extends StatefulWidget {
  const RasterLab({super.key, required this.items, required this.emit});

  /// What to draw, by name, in order.
  final List<(String, Widget)> items;

  final void Function(String line)? emit;

  @override
  State<RasterLab> createState() => _RasterLabState();
}

class _RasterLabState extends State<RasterLab> {
  /// Into the items twice over; -1 is nothing yet.
  int _at = -1;
  Timer? _timer;

  int get _total => widget.items.length * 2;

  @override
  void initState() {
    super.initState();
    // A moment for the app's own first frames and warm-up to pass.
    _timer = Timer(const Duration(seconds: 3), _next);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _next() {
    if (!mounted || _at + 1 >= _total) {
      return;
    }
    setState(() => _at++);
    final (name, _) = widget.items[_at % widget.items.length];
    final pass = _at < widget.items.length ? 1 : 2;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      widget.emit?.call(
        'M $pass:$name '
        '${SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds}',
      );
    });
    _timer = Timer(const Duration(milliseconds: 1500), _next);
  }

  @override
  Widget build(BuildContext context) {
    final at = _at;
    return ColoredBox(
      color: const Color(0xFFF7F5F0),
      child: at < 0 || at >= _total
          ? const SizedBox.expand()
          : KeyedSubtree(
              // A fresh widget each time, never one kept from before.
              key: ValueKey(at),
              child: widget.items[at % widget.items.length].$2,
            ),
    );
  }
}
