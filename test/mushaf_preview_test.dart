import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_app/mushaf_layout.dart';
import 'package:quran_app/quran_data.dart';
import 'package:quran_app/strings.dart';
import 'package:quran_app/theme.dart';

// Renders the Mushaf page view with the app's real fonts to full-resolution
// PNG screenshots (test/previews/*.png), so the page can be checked without a
// phone, and checks the spacing of every surah. Any overflow fails the test.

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
  final shotKey = GlobalKey();

  setUpAll(() async {
    await _loadFonts();
    quran = await QuranData.load();
  });

  Future<void> shot(WidgetTester tester, String name, int surah,
      {double fontSize = 22, int? ayah, bool dark = false, Size size = const Size(1080, 2400), double dpr = 2.625}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: shotKey,
      child: MaterialApp(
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
      ),
    ));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: dpr);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File('test/previews/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('Al-Fatiha', (t) => shot(t, '01_fatiha', 1));
  testWidgets('Al-Baqarah', (t) => shot(t, '02_baqarah', 2));
  testWidgets('Al-Anam', (t) => shot(t, '06_anam', 6));
  testWidgets('Ayat al-Kursi while recited', (t) => shot(t, '02_kursi_playing', 2, ayah: 255));
  testWidgets('Large text at night', (t) => shot(t, '18_kahf_large_night', 18, fontSize: 30, dark: true));
  testWidgets('Small phone', (t) => shot(t, '36_yasin_small_phone', 36, size: const Size(720, 1520), dpr: 2.0));

  testWidgets('Spacing of every surah', (tester) async {
    for (final fontSize in [22.0, 30.0]) {
      final style = quranStyle(fontSize, Colors.black);
      const width = 412 - 2 * FrameSlice.inset - 2;
      var lines = 0, wide = 0, kashidas = 0;
      var maxRatio = 0.0, sum = 0.0;
      final watch = Stopwatch()..start();
      for (var s = 1; s <= 114; s++) {
        final layout = MushafLayout.compute(quran.view(s).ayahs, style, width, TextScaler.noScaling);
        for (final line in layout.lines.take(layout.lines.length - 1)) {
          if (line.words.length < 2) continue;
          final r = line.gap / layout.space;
          lines++;
          sum += r;
          if (r > maxRatio) maxRatio = r;
          if (r > 1.3) wide++;
          for (final w in line.words) {
            kashidas += w.kashidas;
          }
        }
      }
      final all = watch.elapsedMilliseconds;
      watch.reset();
      MushafLayout.compute(quran.view(2).ayahs, style, width, TextScaler.noScaling);
      // ignore: avoid_print
      print('::notice::Font $fontSize: $lines justified lines; gap/space avg ${(sum / lines).toStringAsFixed(2)}, '
          'max ${maxRatio.toStringAsFixed(2)}, lines above 1.3: $wide; kashidas $kashidas; '
          'all 114 surahs in $all ms, Al-Baqarah in ${watch.elapsedMilliseconds} ms');
      expect(sum / lines, lessThan(1.0));
    }
  });
}
