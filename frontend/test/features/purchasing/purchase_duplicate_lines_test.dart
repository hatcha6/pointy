// Field telemetry, النسيم, 29 November 2026: a double tap on a catalog tile put
// one cable on two draft lines; the server refused the order every time and
// the buyer, shown a bare "not sent" with "retrying is safe", retried twelve
// times. These pin the three fixes: the race, the name, and no retry button.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_frontend/l10n/generated/app_localizations.dart';
import 'package:pointy_frontend/src/core/result.dart';
import 'package:pointy_frontend/src/data/models/product.dart';
import 'package:pointy_frontend/src/data/models/product_query.dart';
import 'package:pointy_frontend/src/data/models/product_variant.dart';
import 'package:pointy_frontend/src/data/models/product_variant_page.dart';
import 'package:pointy_frontend/src/data/models/purchase_duplicate_lines.dart';
import 'package:pointy_frontend/src/data/models/purchase_submission.dart';
import 'package:pointy_frontend/src/data/repositories/catalog_repository.dart';
import 'package:pointy_frontend/src/data/repositories/purchase_repository.dart';
import 'package:pointy_frontend/src/data/services/pos_api_service.dart';
import 'package:pointy_frontend/src/features/purchasing/view_models/purchase_view_model.dart';
import 'package:pointy_frontend/src/features/purchasing/views/purchase_result/purchase_result_failure_view.dart';
import 'package:pointy_frontend/src/shared/design/design.dart';

void main() {
  const cable = ProductVariant(
    id: 2524,
    productId: 1379,
    sku: '3019',
    unitPrice: 10,
    productName: 'كابل شحن تايب سي',
  );
  const earbuds = ProductVariant(
    id: 2416,
    productId: 1343,
    sku: '2984',
    unitPrice: 30,
    productName: 'سماعة بلوتوث',
  );

  test('a double tap during the cost lookup lands on one line', () async {
    final viewModel = PurchaseViewModel(
      _FakeCatalogRepository(),
      _FakePurchaseRepository(),
    );

    // Both taps start before either cost lookup has answered.
    await Future.wait([
      viewModel.addVariant(cable, source: 'purchase_catalog_tile'),
      viewModel.addVariant(cable, source: 'purchase_catalog_tile'),
    ]);

    expect(viewModel.draft, hasLength(1));
    expect(viewModel.draft.single.quantity, 2);
  });

  test('purchaseDuplicateLineNames lists each repeated product once', () {
    PurchaseDraftLine line(ProductVariant variant) =>
        PurchaseDraftLine(variant: variant, quantity: 1, unitCost: 5);

    expect(purchaseDuplicateLineNames([line(cable), line(earbuds)]), isEmpty);
    expect(
      purchaseDuplicateLineNames([
        line(cable),
        line(earbuds),
        line(cable),
        line(cable),
      ]),
      ['كابل شحن تايب سي'],
    );
  });

  testWidgets('the refusal names the product and offers no retry', (
    tester,
  ) async {
    var backed = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: PointyTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PurchaseResultFailureView(
              error: const PurchaseDuplicateLinesException([
                'كابل شحن تايب سي',
              ]),
              saving: false,
              onRetry: () => fail('a duplicate draft must not offer retry'),
              onEditInvoice: () {},
              onBack: () => backed = true,
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('كابل شحن تايب سي'), findsOneWidget);
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    expect(find.text(l10n.retryButton), findsNothing);

    await tester.tap(find.text(l10n.purchaseResultBackToDraft));
    expect(backed, isTrue);
  });
}

class _FakeCatalogRepository extends CatalogRepository {
  _FakeCatalogRepository() : super(PosApiService());

  @override
  Future<Result<ProductVariantPage>> loadProductVariants({
    required ProductQuery query,
    int page = 1,
  }) async => const Ok(ProductVariantPage(variants: [], hasMore: false));

  @override
  Future<Result<Product>> loadProduct(int id) async =>
      Error(Exception('product $id not found'));
}

class _FakePurchaseRepository extends PurchaseRepository {
  _FakePurchaseRepository() : super(PosApiService());

  @override
  Future<Result<double?>> loadLastProductCost(
    int productId, {
    int? variantId,
  }) async => const Ok(4.5);
}
