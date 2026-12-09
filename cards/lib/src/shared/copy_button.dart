import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/generated/app_localizations.dart';
import 'haptics.dart';
import 'micro.dart';

/// How a [CopyButton] is drawn.
enum CopyButtonStyle {
  /// The page's own filled button.
  filled,

  /// White on a deep coloured surface (the mail's address card).
  onDeep,
}

/// Copies [text], and says so where the finger is: its mark turns into a
/// tick and its words into «تم النسخ» for two seconds.
class CopyButton extends StatefulWidget {
  const CopyButton({
    super.key,
    required this.text,
    required this.label,
    this.style = CopyButtonStyle.filled,
    this.deep,
    this.expand = false,
    this.onCopied,
  });

  final String text;
  final String label;
  final CopyButtonStyle style;

  /// The surface colour an [CopyButtonStyle.onDeep] button's words take.
  final Color? deep;

  /// As wide as it may be.
  final bool expand;

  /// Told after each copy (analytics).
  final VoidCallback? onCopied;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _done = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    Haptics.success();
    widget.onCopied?.call();
    if (!mounted) {
      return;
    }
    setState(() => _done = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _done = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mark = MarkSwitcher(
      child: Icon(
        _done ? Icons.check_rounded : Icons.copy_rounded,
        key: ValueKey(_done),
        size: 18,
      ),
    );
    final label = Semantics(
      liveRegion: _done,
      child: Text(_done ? l10n.tempMailCopied : widget.label),
    );
    final button = switch (widget.style) {
      CopyButtonStyle.onDeep => FilledButton.icon(
        onPressed: _copy,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: widget.deep,
          minimumSize: const Size(0, 44),
        ),
        icon: mark,
        label: label,
      ),
      CopyButtonStyle.filled => FilledButton.icon(
        onPressed: _copy,
        icon: mark,
        label: label,
      ),
    };
    return widget.expand
        ? SizedBox(width: double.infinity, child: button)
        : button;
  }
}
