import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../design/cards_tokens.dart';

/// A soft block where content is about to be, with a light sweeping across
/// it (still when the system asks for reduced motion).
///
/// Every skeleton on screen follows one clock and only repaints: a loading
/// page of twenty blocks used to run twenty controllers and rebuild twenty
/// widgets each frame. A skeleton in a hidden tab does not keep the clock
/// running.
class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height,
    this.radius = CardsRadii.field,
    this.aspectRatio,
  });

  final double? width;
  final double? height;
  final double radius;
  final double? aspectRatio;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> {
  bool _joined = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moving =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (moving && !_joined) {
      _SweepClock.instance.join();
    } else if (!moving && _joined) {
      _SweepClock.instance.leave();
    }
    _joined = moving;
  }

  @override
  void dispose() {
    if (_joined) {
      _SweepClock.instance.leave();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest;
    final light = Color.lerp(base, scheme.surface, 0.7)!;
    Widget box = CustomPaint(
      painter: _SweepPainter(
        clock: _joined ? _SweepClock.instance : null,
        base: base,
        light: light,
        radius: widget.radius,
      ),
      // A Container, not a SizedBox: with no width it fills the row, as the
      // decorated block it replaces did.
      // ignore: sized_box_for_whitespace
      child: Container(width: widget.width, height: widget.height),
    );
    if (widget.aspectRatio != null) {
      box = AspectRatio(aspectRatio: widget.aspectRatio!, child: box);
    }
    return ExcludeSemantics(child: RepaintBoundary(child: box));
  }
}

/// The one sweep every skeleton follows: runs while any skeleton is shown.
class _SweepClock extends ChangeNotifier {
  _SweepClock._();

  static final instance = _SweepClock._();

  static const _period = Duration(milliseconds: 1400);

  late final Ticker _ticker = Ticker(_tick, debugLabel: 'skeleton');
  int _users = 0;

  /// Where the sweep is, 0 to 1.
  double value = 0;

  void join() {
    if (_users++ == 0) {
      _ticker.start();
    }
  }

  void leave() {
    if (--_users == 0) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    value =
        (elapsed.inMicroseconds % _period.inMicroseconds) /
        _period.inMicroseconds;
    notifyListeners();
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter({
    required this.clock,
    required this.base,
    required this.light,
    required this.radius,
  }) : super(repaint: clock);

  /// Null while still: the block is drawn once.
  final _SweepClock? clock;
  final Color base;
  final Color light;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (clock?.value ?? 0) * 3 - 1;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(t - 1, 0),
        end: Alignment(t + 1, 0),
        colors: [base, light, base],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.clock != clock ||
      old.base != base ||
      old.light != light ||
      old.radius != radius;
}
