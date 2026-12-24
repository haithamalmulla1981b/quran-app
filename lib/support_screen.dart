import 'dart:async';

import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'theme.dart';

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
      _error = 'تعذر تحميل الأسعار، تحقق من الاتصال';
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
              .showSnackBar(const SnackBar(content: Text('لم تكتمل العملية. لم يتم خصم أي مبلغ.')));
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
        title: Text('جزاك الله خيرًا', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
        content: const Text('شكرًا لمساهمتك في استمرار التطبيق وتطويره.', style: TextStyle(fontSize: 17)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسنًا'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final sel = _shown.where((e) => e.id == _selected).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('ساهم')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('«خيركم من تعلّم القرآن وعلّمه»',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 20, color: p.ink, height: 1.8)),
          const SizedBox(height: 4),
          Text('التطبيق مجاني بالكامل وبلا إعلانات. مساهمتك تساعد على استمراره وتطويره.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.muted, height: 1.7)),
          const SizedBox(height: 16),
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
                        TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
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
                                    sel == null ? 'ساهم' : 'ساهم بـ ${sel.price}${_monthly ? ' شهريًا' : ''}',
                                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _monthly ? 'الدفع عبر Google Play · يمكن الإلغاء في أي وقت من Google Play' : 'الدفع عبر Google Play',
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
      child: Row(children: [seg('مرة واحدة', false), seg('شهريًا', true)]),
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
