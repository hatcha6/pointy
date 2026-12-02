import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../l10n/generated/app_localizations.dart';
import '../core/analytics/analytics.dart';
import '../design/cards_tokens.dart';
import 'haptics.dart';
import 'otp_code_formatter.dart';

/// A one-time code shown as six boxes.
///
/// The boxes are a picture: over them, the size of them, lies a real text
/// field with its text and caret drawn clear. Every tap, long press and
/// paste lands on that field, so the system does what it does with any code
/// field: offers the code from Messages (iOS) or the SMS (Android) above
/// the keyboard, shows its own «لصق» on a long press, and fills
/// `autocomplete="one-time-code"` on the web. [OtpCodeFormatter] makes a
/// code of whatever arrives: Arabic digits, a whole pasted message, or a
/// filled-in code on top of digits typed. Under the boxes, «لصق الرمز»
/// while the clipboard holds text and the code is not complete.
class PinBoxes extends StatefulWidget {
  const PinBoxes({
    super.key,
    required this.controller,
    this.length = 6,
    this.enabled = true,
    this.error = false,
    this.success = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final int length;
  final bool enabled;
  final bool error;

  /// The code was right: the boxes confirm one after another.
  final bool success;

  /// The code after every change the customer makes: typed, pasted (from
  /// the menu or the button) or filled in.
  final ValueChanged<String>? onChanged;

  @override
  State<PinBoxes> createState() => _PinBoxesState();
}

class _PinBoxesState extends State<PinBoxes> with WidgetsBindingObserver {
  final _focus = FocusNode();

  /// Whether the clipboard holds any text, as far as the phone says without
  /// reading it (no paste prompt). The web cannot tell without reading, so
  /// there the button always shows.
  bool _clipboardHasText = kIsWeb;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_focused);
    WidgetsBinding.instance.addObserver(this);
    _checkClipboard();
  }

  @override
  void didUpdateWidget(PinBoxes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    // Disabled while a code was checked, then back for another try: the
    // keyboard comes back with it, rather than waiting for a tap.
    if (!oldWidget.enabled && widget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.enabled) {
          _focus.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Messages with the code copied.
    if (state == AppLifecycleState.resumed) {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    if (kIsWeb) {
      return;
    }
    bool has;
    try {
      has = await Clipboard.hasStrings();
    } on PlatformException {
      has = false;
    }
    if (mounted && has != _clipboardHasText) {
      setState(() => _clipboardHasText = has);
    }
  }

  void _focused() {
    if (_focus.hasFocus) {
      _checkClipboard();
    }
    setState(() {});
  }

  void _changed() {
    // The boxes fill left to right, so the caret is always after the last
    // digit: a tap between them would otherwise move it, unseen, and the
    // next backspace would take a digit from the middle.
    final value = widget.controller.value;
    final end = value.text.length;
    if (value.selection.isCollapsed &&
        value.selection.baseOffset != end &&
        value.composing.isCollapsed) {
      widget.controller.selection = TextSelection.collapsed(offset: end);
      return;
    }
    setState(() {});
  }

  Future<void> _paste() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    void tell(String text) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    final ClipboardData? data;
    try {
      data = await Clipboard.getData(Clipboard.kTextPlain);
    } on PlatformException {
      // The paste prompt dismissed, or a browser that refuses the read.
      tell(l10n.pasteFailed);
      return;
    }
    if (!mounted) {
      return;
    }
    final code = otpDigits(data?.text ?? '', widget.length);
    if (code.isEmpty) {
      Haptics.warning();
      tell(l10n.pasteNoCode);
      return;
    }
    Haptics.select();
    widget.controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    _focus.requestFocus();
    widget.onChanged?.call(code);
  }

  /// The system's own menu where it draws one for text fields (iOS: it
  /// pastes without asking for permission); Flutter's elsewhere.
  Widget _menu(BuildContext context, EditableTextState field) =>
      SystemContextMenu.isSupportedByField(field)
      ? SystemContextMenu.editableText(editableTextState: field)
      : AdaptiveTextSelectionToolbar.editableText(editableTextState: field);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final text = widget.controller.text;
    final canPaste =
        widget.enabled && _clipboardHasText && text.length < widget.length;
    // A code typed here never shows in a session replay.
    return Sensitive(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              ExcludeSemantics(child: _boxes(theme, text)),
              Positioned.fill(child: _field(l10n)),
            ],
          ),
          AnimatedSize(
            duration: CardsMotion.fast,
            alignment: Alignment.topCenter,
            child: canPaste
                ? Padding(
                    padding: const EdgeInsets.only(top: CardsSpace.xs),
                    child: Center(
                      child: TextButton.icon(
                        onPressed: _paste,
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: Text(l10n.pasteCode),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  /// The real field: the boxes' whole size, so it takes every touch on
  /// them, with nothing of its own drawn.
  Widget _field(AppLocalizations l10n) {
    const none = InputBorder.none;
    return TextSelectionTheme(
      data: const TextSelectionThemeData(
        cursorColor: Colors.transparent,
        selectionColor: Colors.transparent,
        selectionHandleColor: Colors.transparent,
      ),
      child: Semantics(
        label: l10n.codeTitle,
        child: TextField(
          controller: widget.controller,
          focusNode: _focus,
          autofocus: true,
          enabled: widget.enabled,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [OtpCodeFormatter(widget.length)],
          autocorrect: false,
          enableSuggestions: false,
          showCursor: false,
          contextMenuBuilder: _menu,
          magnifierConfiguration: TextMagnifierConfiguration.disabled,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          expands: true,
          maxLines: null,
          style: const TextStyle(color: Colors.transparent),
          decoration: const InputDecoration(
            isCollapsed: true,
            filled: false,
            contentPadding: EdgeInsets.zero,
            border: none,
            enabledBorder: none,
            focusedBorder: none,
            disabledBorder: none,
            errorBorder: none,
            focusedErrorBorder: none,
          ),
          onChanged: widget.onChanged,
        ),
      ),
    );
  }

  Widget _boxes(ThemeData theme, String text) => Directionality(
    textDirection: TextDirection.ltr,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < widget.length; i++) ...[
          if (i > 0)
            SizedBox(
              width: i == widget.length ~/ 2 ? CardsSpace.md : CardsSpace.sm,
            ),
          // Their full width where it fits, narrower on the smallest
          // phones: all six always show.
          Flexible(
            child: _box(
              theme,
              i < text.length ? text[i] : '',
              i == text.length && _focus.hasFocus,
              i,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _box(ThemeData theme, String digit, bool active, int index) {
    final color = widget.error
        ? theme.colorScheme.error
        : widget.success
        ? theme.colorScheme.primary
        : (active ? theme.colorScheme.onSurface : theme.colorScheme.outline);
    return AnimatedContainer(
      // Confirming, each box takes a little longer than the one before it,
      // so the colour runs along the code.
      duration: widget.success
          ? CardsMotion.fast + Duration(milliseconds: 55 * index)
          : CardsMotion.fast,
      width: 46,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(CardsRadii.field),
        border: Border.all(
          color: color,
          width: active || widget.error || widget.success ? 1.8 : 1,
        ),
      ),
      child: AnimatedSwitcher(
        duration: CardsMotion.fast,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: Text(
          digit,
          key: ValueKey(digit),
          style: PointyTypography.numeric(theme.textTheme.headlineSmall!),
        ),
      ),
    );
  }
}
