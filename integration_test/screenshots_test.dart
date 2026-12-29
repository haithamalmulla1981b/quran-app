import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quran_app/home_screen.dart';
import 'package:quran_app/main.dart' as quran;
import 'package:quran_app/mushaf_layout.dart';
import 'package:quran_app/reader_screen.dart';
import 'package:quran_app/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Takes the Google Play screenshots on an Android emulator (see
// .github/workflows/screenshots.yml). Each screenshot is the app as it runs.

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester tester, int ms) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> waitFor(WidgetTester tester, Finder finder, {int seconds = 30}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(String name) async {
    await binding.takeScreenshot(name);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await wait(tester, 1200);
  }

  testWidgets('store screenshots', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setBool('guideHome', true);
    await prefs.setBool('guideReader', true);
    await prefs.setString('lastRead', '18:10');
    await prefs.setStringList('bookmarks', ['2:255', '36:1']);

    quran.main();
    await wait(tester, 1500);
    await binding.convertFlutterSurfaceToImage();
    await wait(tester, 9500);
    await shot('01_intro');

    await waitFor(tester, find.byType(HomeScreen));
    await wait(tester, 2000);
    await shot('02_home');

    // Al-Baqarah as a Mushaf page.
    await tester.tap(find.text(surahLabel(2)).first);
    await waitFor(tester, find.byType(MushafLineView));
    await wait(tester, 2500);
    await shot('03_mushaf');

    // Tap an ayah: listen, bookmark, copy.
    final word = find.descendant(of: find.byType(MushafLineView).at(5), matching: find.byType(RichText)).at(2);
    await tester.tap(word);
    await wait(tester, 1500);
    await shot('04_ayah_actions');

    // Listen from that ayah: it is highlighted while it is recited.
    final listen = find.text('الاستماع من هذه الآية');
    if (listen.evaluate().isNotEmpty) {
      await tester.tap(listen.first);
      await wait(tester, 6000);
      await shot('05_playing');
      final pause = find.byTooltip('إيقاف مؤقت');
      if (pause.evaluate().isNotEmpty) await tester.tap(pause.first);
      await wait(tester, 1000);
    } else {
      await tester.tapAt(const Offset(200, 120));
      await wait(tester, 1200);
    }

    // One ayah per card.
    await tester.tap(find.byTooltip('عرض الآيات منفصلة'));
    await wait(tester, 2000);
    await shot('06_cards');
    await tester.tap(find.byTooltip('عرض المصحف'));
    await wait(tester, 1500);
    await back(tester);

    // Search without diacritics.
    await tester.enterText(find.byType(TextField).first, 'الرحمن الرحيم');
    await wait(tester, 1500);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester, 1500);
    await shot('07_search');
    final clear = find.byIcon(Icons.close_rounded);
    if (clear.evaluate().isNotEmpty) {
      await tester.tap(clear.first);
    } else {
      await tester.tap(find.byIcon(Icons.close).first);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester, 1200);

    // Settings, then the same app in Urdu.
    await tester.tap(find.byTooltip('الإعدادات'));
    await wait(tester, 1500);
    await shot('08_settings');
    await tester.tap(find.text('اردو').first);
    await wait(tester, 1500);
    await shot('09_settings_urdu');
    await back(tester);
    await wait(tester, 800);
    await shot('10_home_urdu');
    await tester.tap(find.text(surahLabel(1)).first);
    await waitFor(tester, find.byType(ReaderScreen));
    await wait(tester, 2500);
    await shot('11_reader_urdu');
    await back(tester);
    await tester.tap(find.byTooltip(t('الإعدادات')));
    await wait(tester, 1200);
    await tester.tap(find.text('العربية').first);
    await wait(tester, 1000);
    await back(tester);

    // Night mode.
    await tester.tap(find.byTooltip('الوضع الليلي'));
    await wait(tester, 1000);
    await tester.tap(find.text(surahLabel(3)).first);
    await waitFor(tester, find.byType(MushafLineView));
    await wait(tester, 2500);
    await shot('12_night');
    await back(tester);
    await tester.tap(find.byTooltip('الوضع الليلي'));
    await wait(tester, 800);

    // The contribution screen.
    await tester.tap(find.byTooltip('ساهم'));
    await wait(tester, 4000);
    await shot('13_support');
  });
}
