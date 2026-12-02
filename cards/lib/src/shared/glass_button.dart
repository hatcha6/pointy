import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/material.dart';

import '../features/shell/cards_tab_bar.dart';

/// A round glass button (back, close, share): the system's own Liquid Glass
/// where the phone draws it (iOS 26 and later), like the status bar and tab
/// bars beside it; our frosted glass elsewhere.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.symbol,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 44,
    this.tint,
  });

  /// The SF Symbol the system's glass button draws (`chevron.left`).
  final String symbol;

  /// The same mark where the button is our own glass.
  final Widget icon;
  final String tooltip;

  /// Given the button's own context, for a sheet that points at it.
  final void Function(BuildContext button) onPressed;

  /// The button's width and height.
  final double size;

  /// The mark's colour when the button stands for something switched on (a
  /// filter in use); the page's ink otherwise.
  final Color? tint;

  /// Tests stand in for an iOS 26 phone with this; null asks the phone.
  @visibleForTesting
  static bool? debugNativeGlass;

  /// How long the button stays our own glass after its page is uncovered:
  /// longer than a sheet's or a dialog's backdrop takes to fade out.
  static const settle = Duration(milliseconds: 400);

  /// How long our glass stays under the native button just made: a new
  /// native view takes a few frames to show, and the button would blink out
  /// meanwhile.
  static const handover = Duration(milliseconds: 250);

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

/// The button is the system's own glass only on a phone that draws it, and
/// only while nothing covers its page. Under a sheet's dimmed backdrop, iOS
/// composes the native buttons with Flutter's drawing above them in one
/// rectangle spanning them all, and the backdrop came out twice as dark
/// there: a dark bar from one button to the next. So, like the native tab
/// bar and chips, the buttons step out while covered, and our own glass
/// stands in. They step out at once, as the sheet starts to rise, and come
/// back only once its backdrop has faded ([GlassButton.settle]): a page is
/// uncovered as soon as a sheet starts to close, with the backdrop still
/// over it.
class _GlassButtonState extends State<GlassButton> {
  bool? _native;
  Timer? _settling;

  /// Our glass under the native button while the native view comes up.
  Timer? _handingOver;

  bool get _phoneDrawsGlass =>
      GlassButton.debugNativeGlass ?? CardsTabBar.nativeGlass;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uncovered =
        _phoneDrawsGlass && (ModalRoute.isCurrentOf(context) ?? true);
    if (!uncovered) {
      _settling?.cancel();
      _settling = null;
      _handingOver?.cancel();
      _handingOver = null;
      _native = false;
    } else if (_native == null) {
      // First shown uncovered: native straight away.
      _native = true;
    } else if (_native == false && _settling == null) {
      _settling = Timer(GlassButton.settle, () {
        _settling = null;
        if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
          setState(() {
            _native = true;
            _handingOver = Timer(GlassButton.handover, () {
              if (mounted) {
                setState(() => _handingOver = null);
              }
            });
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _settling?.cancel();
    _handingOver?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!(_native ?? false)) {
      return _ownGlass(context);
    }
    // One shape for the whole native life of the button, the native view
    // always the same child: were it rebuilt (a Stack around it coming or
    // going), iOS would make a new view, which blinks out for a few frames.
    // Ours sits under the native view, not over it: Flutter's drawing above
    // a native view goes on a layer of its own, which iOS also takes a few
    // frames to show.
    return Stack(
      children: [
        if (_handingOver != null)
          IgnorePointer(child: ExcludeSemantics(child: _ownGlass(context)))
        else
          const SizedBox.shrink(),
        KeyedSubtree(
          key: const ValueKey('native'),
          child: _nativeGlass(context),
        ),
      ],
    );
  }

  Widget _nativeGlass(BuildContext context) {
    final theme = Theme.of(context);
    final tooltip = widget.tooltip;
    final size = widget.size;
    final tint = widget.tint;
    return Semantics(
      button: true,
      label: tooltip,
      child: SizedBox.square(
        dimension: size,
        child: CNButton.icon(
          icon: CNSymbol(
            widget.symbol,
            size: 17,
            color: tint ?? theme.colorScheme.onSurface,
          ),
          onPressed: () => widget.onPressed(context),
          config: CNButtonConfig(
            style: CNButtonStyle.glass,
            width: size,
            minHeight: size,
          ),
        ),
      ),
    );
  }

  Widget _ownGlass(BuildContext context) {
    final theme = Theme.of(context);
    final size = widget.size;
    final tint = widget.tint;
    final dark = theme.brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: BackdropFilter.grouped(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Material(
            color: theme.colorScheme.surface.withValues(
              alpha: dark ? 0.6 : 0.72,
            ),
            shape: CircleBorder(
              side: BorderSide(
                color: (dark ? Colors.white : Colors.black).withValues(
                  alpha: 0.08,
                ),
              ),
            ),
            child: IconButton(
              tooltip: widget.tooltip,
              onPressed: () => widget.onPressed(context),
              icon: widget.icon,
              color: tint ?? theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
