/// Why the card's bank refused a charge, read from the text Moamalat passes
/// on from it (`vpcMessage`, e.g. «Do Not Honour»). Moamalat's own form shows
/// that text as it comes, in English; the app says it in the payer's words.
///
/// The texts are the card networks' standard response descriptions, in
/// whichever spelling a bank uses. A text not known here is [other], and the
/// raw text still goes to analytics (`card_charge_refused`), so new ones can
/// be added as they show up.
enum BankDecline {
  /// «Do Not Honour» (05): the bank said no without a reason. Most often the
  /// card is not enabled for paying online.
  notHonoured,
  insufficientFunds,
  expiredCard,
  invalidCard,

  /// The card is not activated for online purchases: its bank says so in
  /// as many words (in English or Arabic). The payer turns it on with their
  /// bank (its app, a call or a branch).
  notEnabledOnline,

  /// The card may not make this kind of payment (57, 58): online payments
  /// are off for it.
  notPermitted,
  restricted,
  overLimit,

  /// The bank's system is not answering (91, 96).
  bankUnavailable,

  /// Lost, stolen or kept by the bank (41, 43, 04, 07).
  blocked,

  /// The bank's own check (its code) failed.
  authentication,
  other;

  static BankDecline of(String text) {
    // Arabic first: the clean-up below keeps only Latin letters and digits.
    final arabic = text.replaceAll('أ', 'ا').replaceAll('إ', 'ا');
    final notActive = RegExp('غير (مفعل|مفعّل|مفعلة|مفعّلة|منشط|منشطة)');
    final shopping = RegExp('(انترن|شراء|تجار|الكترون|اونلاين)');
    if (notActive.hasMatch(arabic) && shopping.hasMatch(arabic)) {
      return notEnabledOnline;
    }
    final words = text
        .toLowerCase()
        .replaceAll('honor', 'honour')
        .replaceAll(RegExp('[^a-z0-9]+'), ' ')
        .trim();
    bool has(String part) => words.contains(part);
    final online =
        has('online') ||
        has('internet') ||
        has('e commerce') ||
        has('ecommerce') ||
        has('ecom') ||
        has('card not present');
    if (online &&
        (has('not activ') ||
            has('not enabled') ||
            has('inactive') ||
            has('not allowed') ||
            has('not permitted') ||
            has('disabled') ||
            has('not subscribed') ||
            has('not registered'))) {
      return notEnabledOnline;
    }
    if (has('not honour') || has('dont honour') || has('do not hon')) {
      return notHonoured;
    }
    if (has('insufficient') || has('not sufficient') || has('no funds')) {
      return insufficientFunds;
    }
    if (has('expired card') || has('card expired') || has('card is expired')) {
      return expiredCard;
    }
    if (has('invalid card') ||
        has('invalid account') ||
        has('no such card') ||
        has('no card record')) {
      return invalidCard;
    }
    if (has('not permitted') || has('not allowed')) {
      return notPermitted;
    }
    if (has('restricted')) {
      return restricted;
    }
    if (has('exceed') || has('limit')) {
      return overLimit;
    }
    if (has('inoperative') ||
        has('unavailable') ||
        has('malfunction') ||
        has('timeout') ||
        has('timed out')) {
      return bankUnavailable;
    }
    if (has('lost') || has('stolen') || has('pick up') || has('pickup')) {
      return blocked;
    }
    if (has('authentication') ||
        has('3d') ||
        has('otp') ||
        has('cardholder not')) {
      return authentication;
    }
    return other;
  }
}
