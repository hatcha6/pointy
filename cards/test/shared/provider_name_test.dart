import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/l10n/generated/app_localizations.dart';
import 'package:pointy_cards/src/shared/method_tile.dart';

void main() {
  test('every wallet is named in the app\'s language; Arabic keeps the '
      'relay\'s name', () {
    final english = lookupAppLocalizations(const Locale('en'));
    final french = lookupAppLocalizations(const Locale('fr'));
    final arabic = lookupAppLocalizations(const Locale('ar'));
    expect(providerName(english, 'masrafi-pay', 'مصرفي باي'), 'Masrafi Pay');
    expect(providerName(french, 'sahara-pay', 'صحارى باي'), 'Sahara Pay');
    expect(providerName(english, 'sadad', 'سداد'), english.methodSadad);
    expect(providerName(arabic, 'sadad', 'سداد'), 'سداد');
    // A saved payer from before keeps its stored name in Arabic only.
    expect(providerName(english, 'moamalat', 'البطاقات المصرفية'), 'Bank cards');
    // A provider this build does not know: the relay's name, as before.
    expect(providerName(english, 'new-wallet', 'محفظة'), 'محفظة');
  });
}
