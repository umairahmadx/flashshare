import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flashshare/ui/brand_logo.dart';
import 'package:flashshare/ui/theme.dart';

void main() {
  testWidgets('BrandLogo picks the theme-appropriate asset', (tester) async {
    final light = buildTheme(Brightness.light);
    final dark = buildTheme(Brightness.dark);

    await tester.pumpWidget(MaterialApp(
      theme: light,
      darkTheme: dark,
      themeMode: ThemeMode.light,
      home: const Center(child: BrandLogo(size: 40)),
    ));
    await tester.pumpAndSettle();
    var image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, 'assets/logo_light.png');

    await tester.pumpWidget(MaterialApp(
      theme: light,
      darkTheme: dark,
      themeMode: ThemeMode.dark,
      home: const Center(child: BrandLogo(size: 40)),
    ));
    await tester.pumpAndSettle();
    image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, 'assets/logo_dark.png');
    expect(tester.takeException(), isNull);
  });
}
