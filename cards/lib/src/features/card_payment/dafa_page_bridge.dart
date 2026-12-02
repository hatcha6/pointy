import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What the app adds to Dafa's bank-card page in its web view.
///
/// Dafa's page (localbankcards.dafa.ly) is a card with the amount and one
/// button, «ادفع الآن», which loads Moamalat's script and opens its card
/// form. The app presses that button itself as soon as it shows, so the
/// payer lands straight on the card form. Should Dafa change the page and
/// the button not be found, nothing is pressed and the payer taps it.
///
/// It also reports what the page tells the payer, which a session replay
/// cannot show (the page is masked): its status line as it changes, and
/// the errors Moamalat hands Dafa's page, which the page only logs. Any run
/// of six digits or more is masked in the page before it is sent, so no card
/// number leaves it.
abstract final class DafaPageBridge {
  /// The JavaScript channel the script reports on.
  static const channel = 'DaftarPay';

  /// Only Dafa's own page is touched.
  static bool isDafaPage(Uri url) => url.host == 'localbankcards.dafa.ly';

  /// Run once the page has loaded; running it again is harmless.
  static const script =
      '''
(function () {
  if (window.__daftarPay) return;
  window.__daftarPay = true;
  function post(kind, text) {
    try {
      text = String(text == null ? '' : text)
        .replace(/[0-9\\u0660-\\u0669](?:[ -]?[0-9\\u0660-\\u0669]){5,}/g, '•••')
        .slice(0, 200);
      $channel.postMessage(JSON.stringify({ kind: kind, text: text }));
    } catch (e) {}
  }
  var error = console.error;
  console.error = function () {
    try {
      var first = arguments[0];
      if (typeof first === 'string' && first.indexOf('Moamalat Error') === 0) {
        var detail = arguments[1];
        post('gateway_error',
          typeof detail === 'string' ? detail : JSON.stringify(detail));
      }
    } catch (e) {}
    return error.apply(console, arguments);
  };
  // Moamalat's form is an iframe its script adds as #Lightbox and removes
  // on close. The app blacks the page out of replay while it is up: told
  // the moment the pay button is pressed, and on every change of the frame.
  var formOpen = false;
  function form(open) {
    if (open !== formOpen) {
      formOpen = open;
      post(open ? 'form_open' : 'form_closed', '');
    }
  }
  function watch() { form(!!document.getElementById('Lightbox')); }
  try {
    new MutationObserver(watch).observe(document.documentElement,
      { childList: true, subtree: true });
  } catch (e) {}
  document.addEventListener('click', function (event) {
    var target = event.target;
    var button = target && target.closest ? target.closest('button') : null;
    if (button && (button.textContent || '').indexOf('ادفع') !== -1) form(true);
  }, true);
  var said = '';
  var pressed = false;
  var started = Date.now();
  var timer = setInterval(function () {
    var line = document.querySelector('.status-msg');
    if (line) {
      var text = (line.textContent || '').trim();
      if (text && text !== said) {
        said = text;
        post(line.classList.contains('text-error') ? 'status_error' : 'status',
          text);
      }
    }
    if (!pressed) {
      var buttons = document.querySelectorAll('button');
      for (var i = 0; i < buttons.length; i++) {
        var button = buttons[i];
        if (!button.disabled &&
            (button.textContent || '').indexOf('ادفع') !== -1) {
          pressed = true;
          post('auto_open', '');
          form(true);
          button.click();
          break;
        }
      }
    }
    if (Date.now() - started > 30 * 60 * 1000) clearInterval(timer);
  }, 250);
})();
''';

  /// A message from [script], or null for one it did not send.
  static DafaPageNote? read(String message) {
    try {
      final decoded = jsonDecode(message);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final kind = decoded['kind'];
      final text = decoded['text'];
      if (kind is! String || !DafaPageNote.kinds.contains(kind)) {
        return null;
      }
      return DafaPageNote(kind, text is String ? text : '');
    } on FormatException {
      return null;
    }
  }
}

/// Something Dafa's page showed or did, as [DafaPageBridge.script] saw it.
@immutable
class DafaPageNote {
  const DafaPageNote(this.kind, this.text);

  /// `auto_open` (the app pressed «ادفع الآن»), `status` / `status_error`
  /// (the page's status line), `gateway_error` (Moamalat refused, in its own
  /// words), `alert` (the page's alert(), which the web view does not show
  /// by itself), `form_open` / `form_closed` (Moamalat's card form up or
  /// down).
  final String kind;
  final String text;

  static const kinds = {
    'auto_open',
    'status',
    'status_error',
    'gateway_error',
    'alert',
    'form_open',
    'form_closed',
  };

  /// Moamalat's form went up or came down: the page's own business, kept
  /// out of analytics.
  bool get isForm => kind == 'form_open' || kind == 'form_closed';
}
