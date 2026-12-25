import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import 'app_state.dart';
import 'coach_marks.dart';
import 'hijri_strip.dart';
import 'player_bar.dart';
import 'quran_data.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'strings.dart';
import 'support_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();
  String _query = '';
  final _searchKey = GlobalKey(), _playKey = GlobalKey(), _settingsKey = GlobalKey();
  final _darkKey = GlobalKey(), _tabsKey = GlobalKey(), _supportKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (!app.guideHomeSeen) {
      Future.delayed(const Duration(milliseconds: 900), _showGuide);
    }
  }

  Future<void> _showGuide() async {
    if (!mounted) return;
    app.markGuideHome();
    await showCoachMarks(context, [
      CoachStep(_searchKey, t('البحث'), t('ابحث عن سورة باسمها أو عن آية بكلماتها، ولا يلزم كتابة التشكيل.')),
      CoachStep(_playKey, t('استماع سريع'), t('شغّل تلاوة السورة مباشرة دون فتحها.')),
      CoachStep(_tabsKey, t('السور والعلامات'), t('تنقّل بين قائمة السور والآيات التي حفظت عليها علامة.')),
      CoachStep(_settingsKey, t('الإعدادات'), t('اختر القارئ، وغيّر حجم الخط، وأدر التلاوات المحفوظة.')),
      CoachStep(_supportKey, t('ساهم'), t('ساعد على استمرار التطبيق وتطويره.')),
      CoachStep(_darkKey, t('الوضع الليلي'), t('للقراءة المريحة في الإضاءة المنخفضة.')),
    ]);
  }

  Future<void> _openSettings() async {
    final r = await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    if (r == 'guide') _showGuide();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(int s, [int? a]) {
    if (_query.trim().isNotEmpty) app.addRecentSearch(_query);
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderScreen(surah: s, initialAyah: a)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: app, builder: (context, _) => _build(context));
  }

  DateTime? _lastBack;

  /// Back on the home screen: clears a search first, then needs a second
  /// press within 2 seconds to leave the app. Recitation keeps playing.
  void _onBack() {
    if (_query.isNotEmpty) {
      setState(() {
        _search.clear();
        _query = '';
      });
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t('اضغط رجوع مرة أخرى للخروج'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ));
  }

  Widget _build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final p = paletteOf(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('القرآن الكريم')),
          leading: IconButton(
            tooltip: t('الوضع الليلي'),
            key: _darkKey,
            onPressed: app.toggleDark,
            icon: Icon(app.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
          ),
          actions: [
            IconButton(
              key: _supportKey,
              tooltip: t('ساهم'),
              icon: const Icon(Icons.favorite_border_rounded, color: kGoldLight),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SupportScreen())),
            ),
            IconButton(
              tooltip: t('الإعدادات'),
              icon: const Icon(Icons.settings_rounded),
              key: _settingsKey,
              onPressed: _openSettings,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: TextField(
                key: _searchKey,
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => app.addRecentSearch(v),
                decoration: InputDecoration(
                  hintText: t('ابحث عن سورة أو آية…'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() {
                            _search.clear();
                            _query = '';
                          }),
                        ),
                  filled: true,
                  fillColor: p.page,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.line)),
                  enabledBorder:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.line)),
                ),
              ),
            ),
            if (_query.trim().isEmpty) ...[
              if (app.recentSearches.isNotEmpty) _recent(p),
              const HijriStrip(),
              TabBar(
                key: _tabsKey,
                labelColor: p.accent,
                indicatorColor: p.accent,
                labelStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                tabs: [Tab(text: t('السور')), Tab(text: t('العلامات'))],
              ),
              Expanded(child: TabBarView(children: [_surahList(), _bookmarks()])),
            ] else
              Expanded(child: _results()),
          ],
        ),
        bottomNavigationBar: const PlayerBar(),
      ),
    );
  }

  Widget _surahList() {
    final last = app.lastRead?.split(':').map(int.parse).toList();
    return ListView.builder(
      padding: const EdgeInsets.only(top: 6, bottom: 16),
      itemCount: 114 + (last != null ? 1 : 0),
      itemBuilder: (context, i) {
        if (last != null && i == 0) return _continueCard(last[0], last[1]);
        final s = i + (last != null ? 0 : 1);
        return _surahTile(s, guide: s == 1);
      },
    );
  }

  Widget _continueCard(int s, int a) {
    final p = paletteOf(context);
    return PageCard(
      color: p.accent.withValues(alpha: 0.12),
      child: ListTile(
        onTap: () => _open(s, a),
        leading: Icon(Icons.menu_book_rounded, color: p.accent, size: 30),
        title: Text(t('متابعة القراءة'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        subtitle: Text('${surahLabel(s)} · ${ayahLabel(a)}', style: TextStyle(color: p.muted, fontSize: 15)),
        trailing: Icon(Icons.chevron_left_rounded, color: p.muted),
      ),
    );
  }

  Widget _surahTile(int s, {bool guide = false}) {
    final p = paletteOf(context);
    return PageCard(
      margin: const EdgeInsets.fromLTRB(12, 3, 12, 3),
      child: ListTile(
        onTap: () => _open(s),
        leading: Rosette(s, size: 38),
        title: Text(surahLabel(s), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: p.ink)),
        subtitle: Text(ayahCountLabel(ayahCount(s)), style: TextStyle(color: p.muted, fontSize: 14)),
        trailing: IconButton(
          key: guide ? _playKey : null,
          tooltip: t('استماع'),
          icon: Icon(Icons.play_circle_outline_rounded, color: p.accent),
          onPressed: () => app.audio.playSurah(s),
        ),
      ),
    );
  }

  Widget _bookmarks() {
    final p = paletteOf(context);
    if (app.bookmarks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(t('لا توجد علامات بعد.\nاضغط على أي آية لإضافة علامة.'),
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 17)),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: [
        for (final k in app.bookmarks.reversed)
          Builder(builder: (context) {
            final parts = k.split(':').map(int.parse).toList();
            return _ayahResult(parts[0], parts[1], onDelete: () => app.toggleBookmark(parts[0], parts[1]));
          }),
      ],
    );
  }

  /// Last 5 searches: tap to search again, × to remove one.
  Widget _recent(Palette p) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Icon(Icons.history_rounded, color: p.muted, size: 22),
          ),
          for (final q in app.recentSearches)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: InputChip(
                label: Text(q, style: TextStyle(fontSize: 15, color: p.ink)),
                backgroundColor: p.page,
                side: BorderSide(color: p.line),
                onPressed: () => setState(() {
                  _search.text = q;
                  _search.selection = TextSelection.collapsed(offset: q.length);
                  _query = q;
                  app.addRecentSearch(q);
                }),
                onDeleted: () => app.removeRecentSearch(q),
                deleteIcon: const Icon(Icons.close_rounded, size: 16),
                deleteButtonTooltipMessage: t('حذف'),
              ),
            ),
          TextButton(
            onPressed: app.clearRecentSearches,
            child: Text(t('مسح الكل'), style: TextStyle(color: p.muted, fontSize: 14)),
          ),
        ],
      ),
    );
  }

  Widget _results() {
    final p = paletteOf(context);
    final q = normalizeArabic(_query.trim());
    final lq = _query.trim().toLowerCase();
    final surahs = [
      for (var s = 1; s <= 114; s++)
        if (normalizeArabic(surahNameAr(s)).contains(q) ||
            surahNameEn(s).toLowerCase().contains(lq) ||
            s.toString() == lq)
          s,
    ];
    final hits = app.quran.search(_query);
    if (surahs.isEmpty && hits.isEmpty) {
      return Center(
        child: Text(t('لا توجد نتائج'), style: TextStyle(color: p.muted, fontSize: 17)),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: [
        for (final s in surahs.take(20)) _surahTile(s),
        if (hits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Text(
              hits.length >= 60 ? first60Label : matchesLabel(hits.length),
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
          ),
        for (final h in hits) _ayahResult(h.surah, h.ayah),
      ],
    );
  }

  Widget _ayahResult(int s, int a, {VoidCallback? onDelete}) {
    final p = paletteOf(context);
    return PageCard(
      margin: const EdgeInsets.fromLTRB(12, 3, 12, 3),
      child: InkWell(
        onTap: () => _open(s, a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${surahLabel(s)} · ${ayahLabel(a)}',
                        style: const TextStyle(color: kGold, fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(app.quran.ayah(s, a),
                        maxLines: 3, overflow: TextOverflow.ellipsis, style: quranStyle(22, p.ink)),
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  tooltip: t('إزالة'),
                  icon: Icon(Icons.bookmark_remove_outlined, color: p.muted),
                  onPressed: onDelete,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
