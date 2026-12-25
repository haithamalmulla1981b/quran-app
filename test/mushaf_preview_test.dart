import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_app/mushaf_layout.dart';
import 'package:quran_app/quran_data.dart';
import 'package:quran_app/strings.dart';
import 'package:quran_app/theme.dart';

// Renders the Mushaf page view with the app's real fonts to PNG previews
// (test/previews/*.png, written with --update-goldens), so the page can be
// checked without a phone. Any overflow also fails the test.

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
  for (final family in manifest) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  late QuranData quran;

  setUpAll(() async {
    await _loadFonts();
    quran = await QuranData.load();
  });

  Future<void> shot(WidgetTester tester, String name, int surah,
      {double fontSize = 22, int? ayah, bool dark = false, Size size = const Size(1080, 2400), double dpr = 2.625}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(dark),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        appBar: AppBar(title: Text(surahLabel(surah))),
        body: MushafPageView(
          surah: surah,
          view: quran.view(surah),
          fontSize: fontSize,
          initialAyah: ayah,
          currentAyah: ayah,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('previews/$name.png'));
  }

  testWidgets('Al-Fatiha', (t) => shot(t, '01_fatiha', 1));
  testWidgets('Al-Baqarah', (t) => shot(t, '02_baqarah', 2));
  testWidgets('Al-Anam', (t) => shot(t, '06_anam', 6));
  testWidgets('Ayat al-Kursi while recited', (t) => shot(t, '02_kursi_playing', 2, ayah: 255));
  testWidgets('Large text at night', (t) => shot(t, '18_kahf_large_night', 18, fontSize: 30, dark: true));
  testWidgets('Small phone', (t) => shot(t, '36_yasin_small_phone', 36, size: const Size(720, 1520), dpr: 2.0));
}
