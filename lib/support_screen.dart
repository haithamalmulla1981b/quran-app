import 'dart:async';

import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'strings.dart';
import 'theme.dart';

// Al-Baqarah 2:110 (excerpt), exactly as in the Tanzil text.
const _ayah = '\u0648\u064e\u0645\u064e\u0627 '
    '\u062a\u064f\u0642\u064e\u062f\u0651\u0650\u0645\u064f\u0648\u0627\u06df '
    '\u0644\u0650\u0623\u064e\u0646\u0641\u064f\u0633\u0650\u0643\u064f\u0645 '
    '\u0645\u0651\u0650\u0646\u0652 \u062e\u064e\u064a\u0652\u0631\u064d '
    '\u062a\u064e\u062c\u0650\u062f\u064f\u0648\u0647\u064f \u0639\u0650\u0646\u062f\u064e '
    '\u0671\u0644\u0644\u0651\u064e\u0647\u0650';

/// Product IDs to create in Play Console (Monetize → Products).
/// One-time (in-app products, consumable so they can be given again):
const kOnceIds = ['support_5', 'support_10', 'support_20', 'support_50'];

/// Monthly (Subscriptions, each with one monthly auto-renewing base plan):
const kMonthlyIds = ['monthly_5', 'monthly_10', 'monthly_20', 'monthly_50'];

/// «ساهم» screen: voluntary contributions through Google Play Billing.
/// Prices and currency come from Google Play for the user's country.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _loading = true;
  bool _monthly = true;
  String? _error;
  List<ProductDetails> _once = [];
  List<ProductDetails> _subs = [];
  String? _selected; // product id
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {
      if (mounted) setState(() => _busy = false);
    });
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!await _iap.isAvailable()) {
        throw Exception('store');
      }
      final r = await _iap.queryProductDetails({...kOnceIds, ...kMonthlyIds});
      List<ProductDetails> pick(List<String> ids) {
        final seen = <String>{};
        final list = r.productDetails.where((p) => ids.contains(p.id) && seen.add(p.id)).toList()
          ..sort((a, b) => b.rawPrice.compareTo(a.rawPrice));
        return list;
      }

      _once = pick(kOnceIds);
      _subs = pick(kMonthlyIds);
      if (_once.isEmpty && _subs.isEmpty) throw Exception('empty');
      if (_subs.isEmpty) _monthly = false;
      _selectDefault();
    } catch (_) {
      _error = t('تعذر تحميل الأسعار، تحقق من الاتصال');
    }
    if (mounted) setState(() => _loading = false);
  }

  List<ProductDetails> get _shown => _monthly ? _subs : _once;

  /// Picks the second-cheapest option by default (like 10 of 5/10/20/50).
  void _selectDefault() {
    final s = _shown;
    if (s.isEmpty) {
      _selected = null;
      return;
    }
    final asc = [...s]..sort((a, b) => a.rawPrice.compareTo(b.rawPrice));
    _selected = asc[asc.length > 1 ? 1 : 0].id;
  }

  Future<void> _contribute() async {
    final p = _shown.where((e) => e.id == _selected).firstOrNull;
    if (p == null) return;
    setState(() => _busy = true);
    final param = PurchaseParam(productDetails: p);
    try {
      if (_monthly) {
        await _iap.buyNonConsumable(purchaseParam: param);
      } else {
        await _iap.buyConsumable(purchaseParam: param, autoConsume: true);
      }
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.pendingCompletePurchase) await _iap.completePurchase(p);
      if (!mounted) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
          setState(() => _busy = false);
          _thanks();
        case PurchaseStatus.pending:
          break;
        case PurchaseStatus.error:
          setState(() => _busy = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(t('لم تكتمل العملية. لم يتم خصم أي مبلغ.'))));
        case PurchaseStatus.canceled:
        case PurchaseStatus.restored:
          setState(() => _busy = false);
      }
    }
  }

  void _thanks() {
    final p = paletteOf(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.page,
        title: Text(t('جزاك الله خيرًا'), style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
        content: Text(t('شكرًا لمساهمتك في استمرار التطبيق وتطويره.'), style: TextStyle(fontSize: 17)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('حسنًا')))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final sel = _shown.where((e) => e.id == _selected).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(t('ساهم'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('بسم الله الرحمن الرحيم',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 19, color: p.accent, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final para in [
            t('أنا مطوّر هذا التطبيق، أعمل عليه بمفردي وبجهد شخصي، رغبةً في خدمة كتاب الله وتيسير قراءته والاستماع إليه للجميع.'),
            t('التطبيق مجاني بالكامل وبلا إعلانات، وسيبقى كذلك بإذن الله. لكن استمراره وتطويره يحتاجان إلى وقت وجهد وتكاليف.'),
            t('إن نفعك هذا التطبيق، فمساهمتك، مهما كانت صغيرة، تعينني على الاستمرار في هذا العمل وإيصاله إلى قرّاء أكثر حول العالم.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(para, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: p.ink, height: 1.75)),
            ),
          Text('﴿$_ayah﴾', textAlign: TextAlign.center, style: quranStyle(22, p.accent)),
          Text(t('جزاك الله خيرًا، وجعل ذلك في ميزان حسناتك.'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: p.ink, height: 1.7)),
          Text('هيثم محمد الملا', textAlign: TextAlign.center, style: nastaliqStyle(24, kGold)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.page,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kGold, width: 1.5),
            ),
            child: _loading
                ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                : _error != null
                    ? Column(children: [
                        Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: p.muted)),
                        const SizedBox(height: 8),
                        TextButton(onPressed: _load, child: Text(t('إعادة المحاولة'))),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (_once.isNotEmpty && _subs.isNotEmpty) _toggle(p),
                        const SizedBox(height: 14),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 2.4,
                          children: [for (final pd in _shown) _amount(p, pd)],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 54,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: kCreamGold,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: sel == null || _busy ? null : _contribute,
                            child: _busy
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                                : Text(
                                    sel == null ? t('ساهم') : contributeLabel(sel.price, _monthly),
                                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _monthly ? t('الدفع عبر Google Play · يمكن الإلغاء في أي وقت من Google Play') : t('الدفع عبر Google Play'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: p.muted),
                        ),
                      ]),
          ),
        ],
      ),
    );
  }

  Widget _toggle(Palette p) {
    Widget seg(String label, bool monthly) {
      final on = _monthly == monthly;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() {
            _monthly = monthly;
            _selectDefault();
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(color: on ? kPrimary : Colors.transparent, borderRadius: BorderRadius.circular(26)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(label,
                  style: TextStyle(fontSize: 17, fontWeight: on ? FontWeight.w700 : FontWeight.w400, color: on ? kCreamGold : p.muted)),
              if (monthly) ...[
                const SizedBox(width: 6),
                Icon(Icons.favorite_rounded, size: 16, color: on ? kCreamGold : p.muted),
              ],
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.line.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(30)),
      child: Row(children: [seg(t('مرة واحدة'), false), seg(t('شهريًا'), true)]),
    );
  }

  Widget _amount(Palette p, ProductDetails pd) {
    final on = pd.id == _selected;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _selected = pd.id),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? kTurquoise.withValues(alpha: 0.15) : p.page,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? kTurquoise : p.line, width: on ? 2 : 1),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(pd.price,
                style: TextStyle(fontSize: 20, color: p.accent, fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
          ),
        ),
      ),
    );
  }
}
