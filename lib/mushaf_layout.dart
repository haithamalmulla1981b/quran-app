import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'quran_data.dart';
import 'theme.dart';

// Mushaf page view.
//
// The text engine can only justify Arabic by widening the spaces, which
// leaves large gaps between words. So the page is set here, word by word,
// the way a printed Mushaf is: words keep small, even gaps, and each line is
// filled by lengthening the joins between letters (kashida, U+0640) in a few
// of its words.
//
// Display only: the Quran text is never changed, and copying an ayah still
// gives the original Tanzil text.

const _tatweel = '\u0640';
const _arabic = Locale('ar');

// Gaps between words, as a share of the font's own space.
const double _minGap = 0.6; // tightest gap allowed when filling a line
const double _maxGap = 0.95; // widest gap before letters are lengthened
const double _lastGap = 0.8; // gap on a surah's last (unjustified) line
const _maxKashidaPerWord = 3;

bool _isMark(int c) =>
    (c >= 0x064B && c <= 0x065F) ||
    c == 0x0670 ||
    (c >= 0x06D6 && c <= 0x06DC) ||
    (c >= 0x06DF && c <= 0x06E4) ||
    c == 0x06E7 ||
    c == 0x06E8 ||
    (c >= 0x06EA && c <= 0x06ED);

// Letters that join the letter after them, and letters that only join the
// letter before them.
const _joinsForward = 'بتثجحخسشصضطظعغفقكلمنهيىئـ';
const _joinsBack = 'اأإآٱدذرزوؤة';
const _alefs = 'اأإآٱ';

class _Site {
  const _Site(this.index, this.score);
  final int index; // insert the tatweel before this character
  final int score; // higher is a more natural place to lengthen
}

class _WordInfo {
  const _WordInfo(this.sites, this.letters);
  final List<_Site> sites;
  final int letters;
}

/// Where a word may be lengthened: after a letter that joins forward (and
/// its marks), before the next joining letter. The lam-alef ligature and the
/// name of Allah are never broken.
_WordInfo _analyse(String word) {
  final base = <int>[];
  for (var i = 0; i < word.length; i++) {
    if (!_isMark(word.codeUnitAt(i))) base.add(i);
  }
  final letters = base.map((i) => word[i]).join();
  if (letters.contains('لله')) return _WordInfo(const [], base.length);
  final sites = <_Site>[];
  for (var k = 0; k + 1 < base.length; k++) {
    final c = word[base[k]], d = word[base[k + 1]];
    if (!_joinsForward.contains(c)) continue;
    if (!_joinsForward.contains(d) && !_joinsBack.contains(d)) continue;
    if (c == 'ل' && _alefs.contains(d)) continue;
    final score = 'سشصض'.contains(c) ? 3 : (k + 1 == base.length - 1 ? 2 : 1);
    sites.add(_Site(base[k + 1], score));
  }
  return _WordInfo(sites, base.length);
}

/// One word on the page; the ayah's end ornament is glued to its last word.
class MushafWord {
  MushafWord(this.ayah, this.text, this.marker);
  final int ayah;
  final String text;
  final String? marker;
  int kashidaAt = -1;
  int kashidas = 0;
  double width = 0;

  String get shown => kashidas == 0
      ? text
      : '${text.substring(0, kashidaAt)}${_tatweel * kashidas}${text.substring(kashidaAt)}';

  String get _measured => marker == null ? shown : '$shown$marker';
}

class MushafLine {
  const MushafLine(this.words, this.gap);
  final List<MushafWord> words;
  final double gap; // space between neighbouring words
}

class MushafLayout {
  MushafLayout._(this.lines, this.lineOfAyah, this.space);

  final List<MushafLine> lines;

  /// Width of the font's own space, for reference.
  final double space;

  /// Line index where each ayah starts (index = ayah - 1).
  final List<int> lineOfAyah;

  static final _cache = <String, MushafLayout>{};

  static MushafLayout of({
    required int surah,
    required List<String> ayahs,
    required TextStyle style,
    required double width,
    required TextScaler scaler,
  }) {
    final key = '$surah|${scaler.scale(style.fontSize ?? 14)}|${style.fontFamily}|${style.height}|'
        '${width.toStringAsFixed(1)}';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length >= 8) _cache.remove(_cache.keys.first);
    return _cache[key] = compute(ayahs, style, width, scaler);
  }

  static MushafLayout compute(List<String> ayahs, TextStyle style, double width, TextScaler scaler) {
    final painter = TextPainter(textDirection: TextDirection.rtl, textScaler: scaler, locale: _arabic);
    final widths = <String, double>{};
    double measure(String s) {
      final known = widths[s];
      if (known != null) return known;
      painter.text = TextSpan(text: s, style: style);
      painter.layout();
      return widths[s] = painter.width;
    }

    final space = measure('ا ا') - measure('اا');
    final minGap = space * _minGap, maxGap = space * _maxGap;

    final words = <MushafWord>[];
    for (var a = 1; a <= ayahs.length; a++) {
      final parts = displayAyah(ayahs[a - 1]).split(' ');
      for (var i = 0; i < parts.length; i++) {
        words.add(MushafWord(a, parts[i], i == parts.length - 1 ? '\u00A0\u06DD${arNum(a)}' : null));
      }
    }
    for (final w in words) {
      w.width = measure(w._measured);
    }

    final info = <MushafWord, _WordInfo>{};
    double total(List<MushafWord> ws) => ws.fold<double>(0.0, (sum, w) => sum + w.width);

    MushafLine justify(List<MushafWord> ws) {
      final n = ws.length;
      if (n < 2) return MushafLine(ws, 0.0);
      for (var guard = 0; guard < 200; guard++) {
        if ((width - total(ws)) / (n - 1) <= maxGap) break;
        // Lengthen one more join: spread over the words of the line, one
        // place per word, preferring the most natural places.
        MushafWord? best;
        _Site? bestSite;
        List<int>? bestRank;
        for (var i = 0; i < n; i++) {
          final w = ws[i];
          if (w.kashidas >= _maxKashidaPerWord) continue;
          final wi = info[w] ??= _analyse(w.text);
          if (wi.sites.isEmpty) continue;
          final site = w.kashidas > 0
              ? wi.sites.firstWhere((x) => x.index == w.kashidaAt)
              : wi.sites.reduce((x, y) => y.score >= x.score ? y : x);
          final rank = [wi.letters < 3 ? 1 : 0, w.kashidas, -(2 * site.score + (wi.letters < 6 ? wi.letters : 6)), i];
          if (bestRank == null || _before(rank, bestRank)) {
            best = w;
            bestSite = site;
            bestRank = rank;
          }
        }
        if (best == null) break;
        final oldWidth = best.width;
        if (best.kashidas == 0) best.kashidaAt = bestSite!.index;
        best.kashidas++;
        best.width = measure(best._measured);
        if (total(ws) + (n - 1) * minGap > width) {
          // Too long now: take it back and fill the rest with the gaps.
          best.kashidas--;
          if (best.kashidas == 0) best.kashidaAt = -1;
          best.width = oldWidth;
          break;
        }
      }
      return MushafLine(ws, (width - total(ws)) / (n - 1));
    }

    // Choose all the line breaks of the surah together (as in Knuth-Plass),
    // so that no line is left with more room than its words can take up.
    final tatweel = measure(_tatweel);
    final n = words.length;
    final sumW = List<double>.filled(n + 1, 0), sumCap = List<double>.filled(n + 1, 0);
    for (var i = 0; i < n; i++) {
      final wi = info[words[i]] ??= _analyse(words[i].text);
      sumW[i + 1] = sumW[i] + words[i].width;
      sumCap[i + 1] = sumCap[i] + (wi.sites.isEmpty ? 0 : tatweel * _maxKashidaPerWord);
    }
    final best = List<double>.filled(n + 1, double.infinity);
    final from = List<int>.filled(n + 1, 0);
    best[0] = 0;
    for (var j = 1; j <= n; j++) {
      for (var i = j - 1; i >= 0; i--) {
        final count = j - i;
        final natural = sumW[j] - sumW[i] + (count - 1) * minGap;
        if (natural > width && count > 1) break; // adding words only makes it longer
        final room = width - natural;
        double badness;
        if (j == n) {
          badness = 0; // the surah's last line is not stretched
        } else if (count == 1) {
          badness = room <= sumCap[j] - sumCap[i] ? 60 : 3000; // a word alone on its line
        } else {
          final stretch = (count - 1) * (maxGap - minGap) + sumCap[j] - sumCap[i];
          final r = room / stretch;
          badness = r <= 1 ? 100 * r * r * r : 100 + 2000 * (r - 1) * (r - 1);
        }
        final cost = best[i] + (10 + badness) * (10 + badness);
        if (cost < best[j]) {
          best[j] = cost;
          from[j] = i;
        }
      }
    }
    final ends = <int>[];
    for (var j = n; j > 0; j = from[j]) {
      ends.add(j);
    }
    final lines = <MushafLine>[];
    var start = 0;
    for (final end in ends.reversed) {
      final ws = words.sublist(start, end);
      if (end == n) {
        final k = ws.length;
        final room = k < 2 ? 0.0 : (width - total(ws)) / (k - 1);
        lines.add(MushafLine(ws, k < 2 ? 0.0 : (room < space * _lastGap ? room : space * _lastGap)));
      } else {
        lines.add(justify(ws));
      }
      start = end;
    }
    painter.dispose();

    final lineOfAyah = List<int>.filled(ayahs.length, 0);
    final seen = List<bool>.filled(ayahs.length, false);
    for (var l = 0; l < lines.length; l++) {
      for (final w in lines[l].words) {
        if (!seen[w.ayah - 1]) {
          seen[w.ayah - 1] = true;
          lineOfAyah[w.ayah - 1] = l;
        }
      }
    }
    return MushafLayout._(lines, lineOfAyah, space);
  }

  static bool _before(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] < b[i];
    }
    return false;
  }
}

/// One justified line of the page.
class MushafLineView extends StatelessWidget {
  const MushafLineView({
    super.key,
    required this.line,
    required this.width,
    required this.height,
    required this.style,
    required this.scaler,
    required this.markerColor,
    required this.highlight,
    this.onTap,
  });

  final MushafLine line;
  final double width, height;
  final TextStyle style;
  final TextScaler scaler;
  final Color Function(int ayah) markerColor;
  final Color? Function(int ayah) highlight;
  final void Function(int ayah)? onTap;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < line.words.length; i++) {
      final w = line.words[i];
      final bg = highlight(w.ayah);
      if (i > 0) {
        final joined = bg != null && line.words[i - 1].ayah == w.ayah;
        children.add(SizedBox(width: line.gap, height: height, child: joined ? CustomPaint(painter: _Fill(bg)) : null));
      }
      children.add(GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null ? null : () => onTap!(w.ayah),
        child: CustomPaint(
          painter: bg == null ? null : _Fill(bg),
          child: SizedBox(
            height: height,
            child: Center(
              child: RichText(
            textDirection: TextDirection.rtl,
            textScaler: scaler,
            locale: _arabic,
            softWrap: false,
            maxLines: 1,
                text: TextSpan(style: style, children: [
                  TextSpan(text: w.shown),
                  if (w.marker != null) TextSpan(text: w.marker, style: TextStyle(color: markerColor(w.ayah))),
                ]),
              ),
            ),
          ),
        ),
      ));
    }
    final row = Row(textDirection: TextDirection.rtl, mainAxisSize: MainAxisSize.min, children: children);
    return SizedBox(
      width: width,
      height: height,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        // A single word too long for the line (very large text) is shrunk to fit.
        child: line.words.length == 1 && line.words.first.width > width
            ? FittedBox(fit: BoxFit.scaleDown, child: row)
            : row,
      ),
    );
  }
}

/// Highlight behind a word: a plain rectangle, so highlighted words and
/// lines meet without hairline seams.
class _Fill extends CustomPainter {
  _Fill(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = color
        ..isAntiAlias = false);

  @override
  bool shouldRepaint(_Fill old) => old.color != color;
}

/// The whole surah as Mushaf pages inside the illuminated frame.
class MushafPageView extends StatelessWidget {
  const MushafPageView({
    super.key,
    required this.surah,
    required this.view,
    required this.fontSize,
    this.currentAyah,
    this.flashAyah,
    this.initialAyah,
    this.isBookmarked,
    this.onTapAyah,
    this.itemScrollController,
    this.itemPositionsListener,
    this.onLayout,
  });

  final int surah;
  final SurahView view;
  final double fontSize;
  final int? currentAyah, flashAyah, initialAyah;
  final bool Function(int ayah)? isBookmarked;
  final void Function(int ayah)? onTapAyah;
  final ItemScrollController? itemScrollController;
  final ItemPositionsListener? itemPositionsListener;
  final void Function(MushafLayout layout)? onLayout;

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = quranStyle(fontSize, p.ink);
    return LayoutBuilder(builder: (context, box) {
      // 1 dp of slack on each side keeps rounding from ever overflowing.
      final width = box.maxWidth - 2 * FrameSlice.inset - 2;
      final layout = MushafLayout.of(surah: surah, ayahs: view.ayahs, style: style, width: width, scaler: scaler);
      onLayout?.call(layout);
      final lineHeight = scaler.scale(fontSize) * (style.height ?? 1);
      final start = initialAyah;
      return ScrollablePositionedList.builder(
        itemScrollController: itemScrollController,
        itemPositionsListener: itemPositionsListener,
        initialScrollIndex: start == null ? 0 : 1 + layout.lineOfAyah[start.clamp(1, view.ayahs.length) - 1],
        initialAlignment: start == null ? 0 : 0.25,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: layout.lines.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return FrameSlice(
              first: true,
              child: Column(children: [
                SurahCartouche(surah),
                if (view.basmala != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(view.basmala!, textAlign: TextAlign.center, style: quranStyle(fontSize * 0.95, p.ink)),
                  ),
                const SizedBox(height: 4),
              ]),
            );
          }
          if (i > layout.lines.length) return const FrameSlice(last: true, child: SizedBox(height: 10));
          return FrameSlice(
            child: Center(
              child: MushafLineView(
                line: layout.lines[i - 1],
                width: width,
                height: lineHeight,
                style: style,
                scaler: scaler,
                markerColor: (a) => a == currentAyah || (isBookmarked?.call(a) ?? false) ? kTurquoise : kGold,
                highlight: (a) => a == currentAyah || a == flashAyah ? p.highlight : null,
                onTap: onTapAyah,
              ),
            ),
          );
        },
      );
    });
  }
}
