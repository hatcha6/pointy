// Dev-only (safe to delete): shared by the preview harnesses.
import 'package:flutter/widgets.dart';

/// `&duo=1`: the system column the iPhone Duo keeps down its right edge
/// (closed, and open on its side), for a browser sized as that screen:
/// 466 x 678 closed, 951 x 669 open on its side. The real column is the
/// system's: confirm on the simulator.
class DuoColumn extends StatelessWidget {
  const DuoColumn({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!on) {
      return child;
    }
    const column = EdgeInsets.only(right: 88);
    final view = MediaQueryData.fromView(View.of(context));
    return MediaQuery(
      data: view.copyWith(padding: column, viewPadding: column),
      child: child,
    );
  }
}
