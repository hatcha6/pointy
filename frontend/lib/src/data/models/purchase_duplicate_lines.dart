import 'purchase_submission.dart';

/// The draft names one product on more than one line.
///
/// The server refuses such an order outright, and sending it again never
/// helps, so the workspace stops before sending and says which product is
/// repeated. It does not merge the lines itself: they can carry different
/// costs or units, and which one is right is the buyer's call.
class PurchaseDuplicateLinesException implements Exception {
  const PurchaseDuplicateLinesException(this.productNames);

  /// Each repeated product once, in draft order.
  final List<String> productNames;

  @override
  String toString() =>
      'PurchaseDuplicateLinesException(${productNames.join(', ')})';
}

/// The products [lines] name more than once, each listed once in draft order.
List<String> purchaseDuplicateLineNames(Iterable<PurchaseDraftLine> lines) {
  final seen = <int>{};
  final repeated = <int>{};
  final names = <String>[];
  for (final line in lines) {
    final id = line.variant.id;
    if (!seen.add(id) && repeated.add(id)) {
      names.add(line.variant.displayLabel);
    }
  }
  return names;
}
