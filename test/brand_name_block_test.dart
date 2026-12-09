import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kayan_assistant/app/brand_name_block.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// The name as it is drawn over the logo in the picture of the top strip.
Finder preview(String words) => find.byWidgetPredicate(
  (Widget w) => w is Text && w.data == words && w.style?.fontSize == 20,
);

void main() {
  testWidgets('the picture follows the name as it is typed', (
    WidgetTester tester,
  ) async {
    final CompanyBrand brand = CompanyBrand(name: 'كيان');
    int saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrandNameBlock(
            brand: brand,
            hideHeader: false,
            onChanged: (String v) => brand.name = v,
            onSave: () => saves++,
          ),
        ),
      ),
    );
    // The name sits in the picture over the logo.
    expect(preview('كيان'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'كيان للتجارة');
    await tester.pump();

    // The name over the logo is the one being typed, without waiting for the
    // next thing that happens to redraw the page.
    expect(preview('كيان للتجارة'), findsOneWidget);
    expect(brand.name, 'كيان للتجارة');
    expect(saves, 0);

    await tester.pump(const Duration(milliseconds: 700));
    expect(saves, 1);
  });

  testWidgets('an empty name falls back to the words «اسم الشركة»', (
    WidgetTester tester,
  ) async {
    final CompanyBrand brand = CompanyBrand(name: 'كيان');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrandNameBlock(
            brand: brand,
            hideHeader: false,
            onChanged: (String v) => brand.name = v,
            onSave: () {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(preview('اسم الشركة'), findsOneWidget);
  });

  testWidgets('the hidden strip says so instead of showing the name', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrandNameBlock(
            brand: CompanyBrand(name: 'كيان'),
            hideHeader: true,
            onChanged: (String v) {},
            onSave: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('الشريط العلوي مخفي'), findsOneWidget);
  });
}
