import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_controller.dart';
import 'lang.dart';
import 'quran_data.dart';

/// App-wide state: text, audio and saved preferences.
class AppState extends ChangeNotifier {
  late final QuranData quran;
  final AudioController audio = AudioController();
  late final SharedPreferences _prefs;

  bool dark = false;
  String lang = 'ar'; // 'ar' or 'ur' (UI only; Quran text stays Arabic)
  double fontSize = 22;
  bool pageView = true; // continuous Mushaf-style text
  bool guideHomeSeen = false;
  bool guideReaderSeen = false;
  int hijriAdjust = 0; // days, -2..+2, to match local moon sighting
  List<String> recentSearches = []; // newest first, at most 5
  List<String> bookmarks = []; // "s:a"
  String? lastRead; // "s:a"

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    quran = await QuranData.load();
    dark = _prefs.getBool('dark') ?? false;
    lang = _prefs.getString('lang') ?? 'ar';
    currentLang = lang;
    fontSize = _prefs.getDouble('quranFontSize') ?? 22; // new key: resets old larger default
    pageView = _prefs.getBool('pageView') ?? true;
    guideHomeSeen = _prefs.getBool('guideHome') ?? false;
    guideReaderSeen = _prefs.getBool('guideReader') ?? false;
    hijriAdjust = _prefs.getInt('hijriAdjust') ?? 0;
    recentSearches = _prefs.getStringList('recentSearches') ?? [];
    bookmarks = _prefs.getStringList('bookmarks') ?? [];
    lastRead = _prefs.getString('lastRead');
    final rid = _prefs.getString('reciter');
    for (final r in kReciters) {
      if (r.id == rid) audio.reciter = r;
    }
    notifyListeners();
  }

  void setLang(String l) {
    if (l == lang) return;
    lang = l;
    currentLang = l;
    _prefs.setString('lang', l);
    notifyListeners();
  }

  void toggleDark() {
    dark = !dark;
    _prefs.setBool('dark', dark);
    notifyListeners();
  }

  void markGuideHome() {
    guideHomeSeen = true;
    _prefs.setBool('guideHome', true);
  }

  void markGuideReader() {
    guideReaderSeen = true;
    _prefs.setBool('guideReader', true);
  }

  void resetGuides() {
    guideHomeSeen = false;
    guideReaderSeen = false;
    _prefs.setBool('guideHome', false);
    _prefs.setBool('guideReader', false);
  }

  /// Remembers a search (most recent first, last 5, no duplicates).
  void addRecentSearch(String q) {
    final t = q.trim();
    if (t.isEmpty) return;
    recentSearches.remove(t);
    recentSearches.insert(0, t);
    if (recentSearches.length > 5) recentSearches = recentSearches.sublist(0, 5);
    _prefs.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void removeRecentSearch(String q) {
    recentSearches.remove(q);
    _prefs.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void clearRecentSearches() {
    recentSearches = [];
    _prefs.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void setHijriAdjust(int v) {
    hijriAdjust = v.clamp(-2, 2);
    _prefs.setInt('hijriAdjust', hijriAdjust);
    notifyListeners();
  }

  void togglePageView() {
    pageView = !pageView;
    _prefs.setBool('pageView', pageView);
    notifyListeners();
  }

  void setFontSize(double v) {
    fontSize = v;
    _prefs.setDouble('quranFontSize', v);
    notifyListeners();
  }

  bool isBookmarked(int s, int a) => bookmarks.contains('$s:$a');

  void toggleBookmark(int s, int a) {
    final k = '$s:$a';
    if (bookmarks.contains(k)) {
      bookmarks.remove(k);
    } else {
      bookmarks.add(k);
    }
    _prefs.setStringList('bookmarks', bookmarks);
    notifyListeners();
  }

  void setLastRead(int s, int a) {
    lastRead = '$s:$a';
    _prefs.setString('lastRead', lastRead!);
    notifyListeners();
  }

  Future<void> setReciter(Reciter r) async {
    _prefs.setString('reciter', r.id);
    await audio.setReciter(r);
    notifyListeners();
  }
}

final app = AppState();
