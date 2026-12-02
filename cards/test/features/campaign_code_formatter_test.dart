import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/data/models/campaign.dart';
import 'package:pointy_cards/src/features/attribution/campaign_code_formatter.dart';

void main() {
  final formatter = CampaignCodeFormatter();

  void expectInside(TextEditingValue value) {
    final length = value.text.length;
    expect(value.selection.baseOffset, inInclusiveRange(0, length));
    expect(value.selection.extentOffset, inInclusiveRange(0, length));
    if (value.composing.isValid) {
      expect(value.composing.start, inInclusiveRange(0, length));
      expect(value.composing.end, inInclusiveRange(0, length));
    }
  }

  test('what is dropped takes the cursor and the composing word with it', () {
    // A keyboard composing the whole field, with spaces and Arabic in it:
    // the old formatter kept the selection and composing range of this text
    // on a shorter one, and Android refused the value.
    const typed = 'رمز  uni 1 - كود الحملة_x';
    final value = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: typed.length),
        composing: TextRange(start: 0, end: typed.length),
      ),
    );
    expect(value.text, 'UNI1-_X');
    expect(value.text, normalizeCampaignCode(typed));
    expect(value.selection, const TextSelection.collapsed(offset: 7));
    expectInside(value);
  });

  test('a cursor in the middle stays by the same character', () {
    final value = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: 'ab cd',
        // Between «c» and «d».
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    expect(value.text, 'ABCD');
    expect(value.selection, const TextSelection.collapsed(offset: 3));
  });

  test('with the length limit after it, every value stays inside', () {
    final limit = LengthLimitingTextInputFormatter(24);
    const typed = 'promo code ٢٠٢٦ for the summer campaign of 2026';
    var value = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: typed.length),
        composing: TextRange(start: 0, end: typed.length),
      ),
    );
    value = limit.formatEditUpdate(TextEditingValue.empty, value);
    expect(value.text.length, 24);
    expectInside(value);
  });
}
