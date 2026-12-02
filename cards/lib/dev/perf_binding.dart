// Dev-only (safe to delete): the preview harness's `&perf=post` binding, for
// measuring frames on a phone's Safari whose console nobody can read.
//
// Each frame's framework time is split into its phases (animations ticking,
// building, layout, paint, compositing) and posted with the frame's vsync
// time, the same clock as `FrameTiming`, so the two lines join.
import 'package:flutter/widgets.dart';

class PerfBinding extends WidgetsFlutterBinding {
  PerfBinding._(this._emit);

  final void Function(String line) _emit;

  static void ensureInitialized(void Function(String line) emit) {
    PerfBinding._(emit);
  }

  int _animate = 0;

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    final watch = Stopwatch()..start();
    super.handleBeginFrame(rawTimeStamp);
    _animate = watch.elapsedMicroseconds;
  }

  @override
  void drawFrame() {
    final watch = Stopwatch()..start();
    // The same steps the bindings take, one at a time; what super does
    // after them then finds nothing left to do but compositing.
    if (rootElement != null) buildOwner!.buildScope(rootElement!);
    final build = watch.elapsedMicroseconds;
    rootPipelineOwner.flushLayout();
    final layout = watch.elapsedMicroseconds;
    rootPipelineOwner.flushCompositingBits();
    rootPipelineOwner.flushPaint();
    final paint = watch.elapsedMicroseconds;
    super.drawFrame();
    final end = watch.elapsedMicroseconds;
    _emit(
      'PH ${currentSystemFrameTimeStamp.inMicroseconds} $_animate $build '
      '${layout - build} ${paint - layout} ${end - paint}',
    );
  }
}
