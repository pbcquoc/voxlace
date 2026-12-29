import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One-time "Pro" unlock (non-consumable). Create a product with this ID in
/// App Store Connect and Google Play Console.
const kProProductId = 'voxlace_pro_lifetime';

class PurchaseService extends ChangeNotifier {
  PurchaseService._();
  static final instance = PurchaseService._();

  static const _prefKey = 'is_pro';

  /// Owner's own device builds only (`--dart-define=PRO_UNLOCKED=true`); store builds never pass it.
  static const _unlocked = bool.fromEnvironment('PRO_UNLOCKED');
  InAppPurchase get _iap => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  bool isPro = false;
  bool available = false;
  bool busy = false;
  ProductDetails? product;
  String? error;

  String? get price => product?.price;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    isPro = _unlocked || (prefs.getBool(_prefKey) ?? false);
    notifyListeners();
    try {
      _sub = _iap.purchaseStream.listen(
        _onPurchases,
        onError: (Object e) {
          error = '$e';
          busy = false;
          notifyListeners();
        },
      );
      available = await _iap.isAvailable();
      if (available) {
        final res = await _iap.queryProductDetails({kProProductId});
        product = res.productDetails.isEmpty ? null : res.productDetails.first;
      }
    } catch (e) {
      available = false;
      debugPrint('IAP init failed: $e');
    }
    notifyListeners();
  }

  Future<void> buy() async {
    error = null;
    if (product == null) {
      if (kDebugMode) {
        // Lets you test the Pro flow before products exist in the stores.
        await _setPro(true);
        return;
      }
      error = 'unavailable';
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    try {
      await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product!));
    } catch (e) {
      busy = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> restore() async {
    busy = true;
    notifyListeners();
    try {
      await _iap.restorePurchases();
    } catch (e) {
      error = '$e';
    }
    // Restores arrive via the stream; stop the spinner after a moment either way.
    Future.delayed(const Duration(seconds: 4), () {
      busy = false;
      notifyListeners();
    });
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != kProProductId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _setPro(true);
          busy = false;
        case PurchaseStatus.error:
          error = p.error?.message;
          busy = false;
        case PurchaseStatus.canceled:
          busy = false;
        case PurchaseStatus.pending:
          busy = true;
      }
      // StoreKit 2 can deliver an update without a transaction id (e.g. while pending); finishing it would throw
      // inside the plugin. Finish only real transactions, and never let a failed finish break the purchase flow.
      if (p.pendingCompletePurchase && p.purchaseID != null) {
        try {
          await _iap.completePurchase(p);
        } catch (e) {
          debugPrint('completePurchase failed: $e');
        }
      }
    }
    notifyListeners();
  }

  Future<void> _setPro(bool v) async {
    isPro = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, v);
    notifyListeners();
  }

  /// Store screenshots / UI tests: show the Pro state without a purchase (not persisted).
  void debugSetPro(bool v) {
    isPro = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
