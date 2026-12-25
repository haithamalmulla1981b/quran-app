import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'app_state.dart';
import 'coach_marks.dart';
import 'mushaf_layout.dart';
import 'player_bar.dart';
import 'quran_data.dart';
import 'strings.dart';
import 'theme.dart';

class ReaderScreen extends StatefulWidget {
  final int surah;
  final int? initialAyah;
  const ReaderScreen({super.key, required this.surah, this.initialAyah});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  late final SurahView _view = app.quran.view(widget.surah);
  int? _followed;
  int? _flash;
  Timer? _saveTimer;
  final _viewKey = GlobalKey(), _downloadKey = GlobalKey(), _fontKey = GlobalKey();
  final _bodyKey = GlobalKey(), _playKey = GlobalKey(), _repeatKey = GlobalKey();

  // Page view: the surah set as justified Mushaf lines (see mushaf_layout.dart).
  final _pScroll = ItemScrollController();
  final _pPositions = ItemPositionsListener.create();
  MushafLayout? _layout;
  late int _topAyah = widget.initialAyah ?? 1; // first ayah on screen

  int get s => widget.surah;

  /// Where a view opens: the requested ayah, or the one on screen before the
  /// view was switched; null means the top of the surah.
  int? get _startAyah => widget.initialAyah != null || _topAyah > 1 ? _topAyah : null;

  @override
  void initState() {
    super.initState();
    app.audio.addListener(_followAudio);
    _positions.itemPositions.addListener(_onScroll);
    _pPositions.itemPositions.addListener(_onPageScroll);
    if (!app.guideReaderSeen) {
      Future.delayed(const Duration(milliseconds: 800), _showGuide);
    }
    if (widget.initialAyah != null) {
      _flash = widget.initialAyah;
      Future.delayed(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _flash = null);
      });
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    app.audio.removeListener(_followAudio);
    _positions.itemPositions.removeListener(_onScroll);
    _pPositions.itemPositions.removeListener(_onPageScroll);
    super.dispose();
  }

  Future<void> _showGuide() async {
    if (!mounted) return;
    app.markGuideReader();
    await showCoachMarks(context, [
      CoachStep(_bodyKey, t('الآيات'), t('اضغط على أي آية للاستماع منها، أو لإضافة علامة، أو لنسخها.')),
      CoachStep(_playKey, t('التشغيل'), t('استمع إلى التلاوة. تُظلَّل الآية المقروءة، ويستمر الصوت في الخلفية مع إشعار للتحكم.')),
      CoachStep(_repeatKey, t('التكرار'), t('اضغط لتكرار الآية أو السورة، وهو مفيد للحفظ. وبجانبه زر سرعة التلاوة.')),
      CoachStep(_viewKey, t('طريقة العرض'), t('بدّل بين عرض المصحف المتصل وعرض كل آية في بطاقة.')),
      CoachStep(_downloadKey, t('تنزيل السورة'), t('احفظ تلاوة السورة كاملة للاستماع دون إنترنت.')),
      CoachStep(_fontKey, t('حجم الخط'), t('كبّر الخط أو صغّره بما يريح عينيك.')),
    ]);
  }

  DateTime _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Keeps the ayah being recited on screen. Scrolls only when it has left
  /// the visible area, and never while the reader is scrolling by hand.
  void _followAudio() {
    final a = app.audio;
    if (a.surah != s || a.currentAyah == null || a.currentAyah == _followed) return;
    _followed = a.currentAyah;
    if (DateTime.now().difference(_userScrolledAt) < const Duration(seconds: 5)) return;
    if (app.pageView) {
      _followPage(a.currentAyah!);
      return;
    }
    if (!_scroll.isAttached) return;
    final index = a.currentAyah!; // index 0 is the surah header
    for (final p in _positions.itemPositions.value) {
      if (p.index != index) continue;
      // Already comfortably visible: leave the page still.
      if (p.itemLeadingEdge >= 0 && p.itemLeadingEdge < 0.6 && (app.pageView || p.itemTrailingEdge <= 0.85)) {
        return;
      }
    }
    _scroll.scrollTo(
      index: index,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  /// Page view: scroll only when the line where the recited ayah starts is
  /// outside the comfortable reading band of the screen.
  void _followPage(int ayah) {
    final l = _layout;
    if (l == null || !_pScroll.isAttached || ayah > l.lineOfAyah.length) return;
    final index = 1 + l.lineOfAyah[ayah - 1]; // item 0 is the surah header
    for (final p in _pPositions.itemPositions.value) {
      if (p.index == index && p.itemLeadingEdge > 0.1 && p.itemTrailingEdge < 0.72) return;
    }
    _pScroll.scrollTo(
      index: index,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      alignment: 0.25,
    );
  }

  /// Page view: tracks the first ayah on screen and saves it as "last read".
  void _onPageScroll() {
    final l = _layout;
    if (l == null) return;
    final visible = _pPositions.itemPositions.value
        .where((p) => p.itemTrailingEdge > 0.05 && p.index >= 1 && p.index <= l.lines.length);
    if (visible.isEmpty) return;
    final first = visible.map((p) => p.index).reduce((x, y) => x < y ? x : y);
    _topAyah = l.lines[first - 1].words.first.ayah;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) app.setLastRead(s, _topAyah);
    });
  }

  /// A new layout (font size or screen width changed): keep the same ayah
  /// at the top of the screen.
  void _onLayout(MushafLayout layout) {
    final old = _layout;
    _layout = layout;
    if (old == null || identical(old, layout)) return;
    final a = _topAyah.clamp(1, layout.lineOfAyah.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pScroll.isAttached) _pScroll.jumpTo(index: 1 + layout.lineOfAyah[a - 1], alignment: 0.05);
    });
  }

  bool _onUserScroll(UserScrollNotification n) {
    if (n.direction != ScrollDirection.idle) _userScrolledAt = DateTime.now();
    return false;
  }

  /// Remembers the first visible ayah as "last read".
  void _onScroll() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 900), () {
      final visible = _positions.itemPositions.value.where((p) => p.itemTrailingEdge > 0.1);
      if (visible.isEmpty || !mounted) return;
      final first = visible.map((p) => p.index).reduce((x, y) => x < y ? x : y);
      final ayah = first < 1 ? 1 : first;
      _topAyah = ayah;
      app.setLastRead(s, ayah);
    });
  }

  void _showAyahActions(int a) {
    final p = paletteOf(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: p.page,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text('${surahLabel(s)} · ${ayahLabel(a)}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.accent)),
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline_rounded),
              title: Text(t('الاستماع من هذه الآية')),
              onTap: () {
                Navigator.pop(ctx);
                app.audio.playSurah(s, fromAyah: a);
              },
            ),
            ListTile(
              leading: Icon(app.isBookmarked(s, a) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
              title: Text(app.isBookmarked(s, a) ? t('إزالة العلامة') : t('إضافة علامة')),
              onTap: () {
                Navigator.pop(ctx);
                app.toggleBookmark(s, a);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(t('نسخ الآية')),
              onTap: () async {
                Navigator.pop(ctx);
                await Clipboard.setData(ClipboardData(
                    text: '${_view.ayahs[a - 1]} ﴿${arNum(a)}﴾\n[سورة ${surahNameAr(s)}: ${arNum(a)}]'));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('تم النسخ'))));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showFontSize() {
    showModalBottomSheet(
      context: context,
      backgroundColor: paletteOf(context).page,
      builder: (ctx) => ListenableBuilder(
        listenable: app,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(t('حجم الخط'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Slider(
                value: app.fontSize,
                min: 16,
                max: 40,
                divisions: 12,
                label: app.fontSize.round().toString(),
                onChanged: app.setFontSize,
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: app, builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Text(surahLabel(s)),
        actions: [
          IconButton(
            key: _viewKey,
            tooltip: app.pageView ? t('عرض الآيات منفصلة') : t('عرض المصحف'),
            onPressed: app.togglePageView,
            icon: Icon(app.pageView ? Icons.view_agenda_outlined : Icons.menu_book_rounded),
          ),
          KeyedSubtree(key: _downloadKey, child: _DownloadButton(surah: s)),
          IconButton(key: _fontKey, tooltip: t('حجم الخط'), onPressed: _showFontSize, icon: const Icon(Icons.text_fields_rounded)),
        ],
      ),
      body: ListenableBuilder(
        key: _bodyKey,
        listenable: Listenable.merge([app, app.audio]),
        builder: (context, _) => NotificationListener<UserScrollNotification>(
          onNotification: _onUserScroll,
          child: app.pageView
              ? MushafPageView(
                  surah: s,
                  view: _view,
                  fontSize: app.fontSize,
                  currentAyah: app.audio.surah == s ? app.audio.currentAyah : null,
                  flashAyah: _flash,
                  initialAyah: _startAyah,
                  isBookmarked: (a) => app.isBookmarked(s, a),
                  onTapAyah: _showAyahActions,
                  itemScrollController: _pScroll,
                  itemPositionsListener: _pPositions,
                  onLayout: _onLayout,
                )
              : ScrollablePositionedList.builder(
          itemScrollController: _scroll,
          itemPositionsListener: _positions,
          initialScrollIndex: _startAyah ?? 0,
          initialAlignment: _startAyah != null ? 0.1 : 0,
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: _view.ayahs.length + 1,
          itemBuilder: (context, i) => i == 0 ? _header(context) : _ayah(context, i),
          ),
        ),
      ),
      bottomNavigationBar: PlayerBar(surah: s, full: true, playKey: _playKey, repeatKey: _repeatKey),
    ));
  }

  Widget _header(BuildContext context) {
    final p = paletteOf(context);
    return FrameSlice(
      first: true,
      last: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(children: [
          SurahCartouche(s),
          if (_view.basmala != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_view.basmala!,
                  textAlign: TextAlign.center, style: quranStyle(app.fontSize * 0.95, p.ink)),
            ),
        ]),
      ),
    );
  }

  Widget _ayah(BuildContext context, int a) {
    final p = paletteOf(context);
    final playingThis = app.audio.surah == s && app.audio.currentAyah == a;
    final bookmarked = app.isBookmarked(s, a);
    final bg = playingThis || _flash == a ? p.highlight : p.page;
    return PageCard(
      color: bg,
      child: InkWell(
        onTap: () => _showAyahActions(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: displayAyah(_view.ayahs[a - 1]), style: quranStyle(app.fontSize, p.ink)),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Rosette(a, size: app.fontSize * 1.1, active: playingThis || bookmarked),
                    ),
                  ),
                ]),
                textAlign: TextAlign.start,
              ),
              Row(children: [
                Text('${arNum(s)}:${arNum(a)}', style: const TextStyle(fontSize: 13, color: kGold)),
                const Spacer(),
                if (bookmarked) const Icon(Icons.bookmark_rounded, size: 18, color: kGold),
                if (playingThis) Icon(Icons.graphic_eq_rounded, size: 18, color: p.accent),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saves the whole surah's audio for offline listening.
class _DownloadButton extends StatefulWidget {
  final int surah;
  const _DownloadButton({required this.surah});

  @override
  State<_DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends State<_DownloadButton> {
  late Future<bool> _saved = app.audio.isSaved(widget.surah);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app.audio,
      builder: (context, _) {
        final progress = app.audio.downloading[widget.surah];
        if (progress != null) {
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(value: progress, strokeWidth: 3, color: kCreamGold),
            ),
          );
        }
        return FutureBuilder<bool>(
          future: _saved,
          builder: (context, snap) {
            if (snap.data == true) {
              return IconButton(
                tooltip: t('محفوظة للاستماع دون إنترنت'),
                onPressed: null,
                icon: Icon(Icons.download_done_rounded, color: kCreamGold),
              );
            }
            return IconButton(
              tooltip: t('تنزيل السورة'),
              icon: const Icon(Icons.download_rounded),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final ok = await app.audio.downloadSurah(widget.surah);
                messenger.showSnackBar(SnackBar(
                  content: Text(ok ? t('تم حفظ السورة للاستماع دون إنترنت') : t('تعذر التنزيل. تحقق من الاتصال.')),
                ));
                if (mounted) {
                  setState(() {
                    _saved = app.audio.isSaved(widget.surah);
                  });
                }
              },
            );
          },
        );
      },
    );
  }
}
