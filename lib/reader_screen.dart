import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'app_state.dart';
import 'coach_marks.dart';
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
  final Map<int, TapGestureRecognizer> _taps = {};
  final _viewKey = GlobalKey(), _downloadKey = GlobalKey(), _fontKey = GlobalKey();
  final _bodyKey = GlobalKey(), _playKey = GlobalKey(), _repeatKey = GlobalKey();

  // Page view: one continuous text; each ayah's rosette carries a key so the
  // page can scroll to the ayah being recited.
  final _pageScroll = ScrollController();
  final _paraKey = GlobalKey();
  final List<int> _ayahStart = []; // text offset where each ayah starts (index a-1)
  final List<int> _ayahEnd = []; // text offset just after each ayah's end marker
  Timer? _pageSaveTimer;

  int get s => widget.surah;

  @override
  void initState() {
    super.initState();
    app.audio.addListener(_followAudio);
    _positions.itemPositions.addListener(_onScroll);
    if (!app.guideReaderSeen) {
      Future.delayed(const Duration(milliseconds: 800), _showGuide);
    }
    if (app.pageView && widget.initialAyah != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollPageTo(widget.initialAyah!, 0.35, animate: false));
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
    _pageSaveTimer?.cancel();
    _pageScroll.dispose();
    app.audio.removeListener(_followAudio);
    _positions.itemPositions.removeListener(_onScroll);
    for (final t in _taps.values) {
      t.dispose();
    }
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

  /// Page view: scroll only when the recited ayah's marker leaves the
  /// comfortable reading band of the screen.
  void _followPage(int ayah) {
    final y = _ayahEndY(ayah);
    if (y == null) return;
    final h = MediaQuery.of(context).size.height;
    if (y > h * 0.2 && y < h * 0.72) return;
    _scrollPageTo(ayah, 0.45);
  }

  /// Screen y of the line holding the ayah's end marker (page view).
  double? _ayahEndY(int ayah) {
    final para = _paraKey.currentContext?.findRenderObject();
    if (para is! RenderParagraph || !para.attached || ayah > _ayahEnd.length) return null;
    final boxes = para.getBoxesForSelection(
        TextSelection(baseOffset: _ayahEnd[ayah - 1] - 1, extentOffset: _ayahEnd[ayah - 1]));
    if (boxes.isEmpty) return null;
    return para.localToGlobal(Offset(0, boxes.last.top)).dy;
  }

  void _scrollPageTo(int ayah, double alignment, {bool animate = true}) {
    final y = _ayahEndY(ayah);
    if (y == null || !_pageScroll.hasClients) return;
    final h = MediaQuery.of(context).size.height;
    final pos = _pageScroll.position;
    final target = (pos.pixels + y - h * alignment).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (animate) {
      _pageScroll.animateTo(target, duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic);
    } else {
      _pageScroll.jumpTo(target);
    }
  }

  /// Page view: remembers the first ayah whose marker is below the top bar.
  void _savePagePosition() {
    _pageSaveTimer?.cancel();
    _pageSaveTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      final top = MediaQuery.of(context).padding.top + kToolbarHeight + 8;
      for (var a = 1; a <= _view.ayahs.length; a++) {
        final y = _ayahEndY(a);
        if (y != null && y > top) {
          app.setLastRead(s, a);
          return;
        }
      }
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
              ? NotificationListener<ScrollEndNotification>(
                  onNotification: (_) {
                    _savePagePosition();
                    return false;
                  },
                  child: SingleChildScrollView(
                    controller: _pageScroll,
                    padding: const EdgeInsets.only(bottom: 24),
                    child: _page(context),
                  ),
                )
              : ScrollablePositionedList.builder(
          itemScrollController: _scroll,
          itemPositionsListener: _positions,
          initialScrollIndex: widget.initialAyah ?? 0,
          initialAlignment: widget.initialAyah != null ? 0.1 : 0,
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

  /// Page view: the whole surah as one continuous, justified text inside the
  /// illuminated frame. The recited ayah is highlighted in place.
  Widget? _pageCache;
  String _pageSig = '';

  Widget _page(BuildContext context) {
    final p = paletteOf(context);
    // Rebuild the long text only when something visible changed.
    final cur = app.audio.surah == s ? app.audio.currentAyah : null;
    final sig = '$cur|$_flash|${app.fontSize}|${app.dark}|${app.bookmarks.length}|${app.bookmarks.join(',')}';
    if (_pageCache != null && sig == _pageSig) return _pageCache!;
    _pageSig = sig;
    // Slightly tighter word spacing for a continuous Mushaf line.
    final base = quranStyle(app.fontSize, p.ink).copyWith(wordSpacing: -app.fontSize * 0.08);
    // Pure text (no embedded widgets) so lines wrap naturally (no justify: Flutter widens spaces instead of using kashida).
    // Each ayah ends with the font's ornamental marker: U+06DD + its number.
    final spans = <InlineSpan>[];
    _ayahStart.clear();
    _ayahEnd.clear();
    var offset = 0;
    for (var a = 1; a <= _view.ayahs.length; a++) {
      final playing = app.audio.surah == s && app.audio.currentAyah == a;
      final bg = playing || _flash == a ? p.highlight : null;
      final tap = _taps.putIfAbsent(a, () => TapGestureRecognizer()..onTap = () => _showAyahActions(a));
      final text = displayAyah(_view.ayahs[a - 1]);
      final marker = '\u00A0\u06DD${arNum(a)}';
      final markColor = playing || app.isBookmarked(s, a) ? kTurquoise : kGold;
      _ayahStart.add(offset);
      spans.add(TextSpan(text: text, style: base.copyWith(backgroundColor: bg), recognizer: tap));
      spans.add(TextSpan(text: marker, style: base.copyWith(color: markColor, backgroundColor: bg), recognizer: tap));
      offset += text.length + marker.length;
      _ayahEnd.add(offset);
      spans.add(TextSpan(text: ' ', style: base));
      offset += 1;
    }
    return _pageCache = FrameSlice(
      first: true,
      last: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SurahCartouche(s),
        if (_view.basmala != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_view.basmala!, textAlign: TextAlign.center, style: quranStyle(app.fontSize * 0.95, p.ink)),
          ),
        const SizedBox(height: 6),
        RichText(
          key: _paraKey,
          textAlign: TextAlign.start,
          textDirection: TextDirection.rtl,
          textScaler: MediaQuery.textScalerOf(context),
          text: TextSpan(style: base, children: spans),
        ),
      ]),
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
