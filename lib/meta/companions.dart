import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/save.dart';

enum Familiar {
  pip('Pip', 'Orchard fox'),
  buzz('Buzz', 'Honeyrise bee', gate: 'trail_1_6'),
  luna('Luna', 'Moonfen owl', gate: 'trail_2_6'),
  mist('Mist', 'Glacier ray', product: 'pyregrove_mist'),
  spark('Spark', 'Cinder drake', product: 'pyregrove_spark');

  const Familiar(this.title, this.species, {this.gate, this.product});
  final String title, species;
  final String? gate, product;
  bool available(SaveData save, Set<String> owned) => product != null
      ? owned.contains(product)
      : gate == null || save.levels[gate]?.finished == true;
}

final companions = CompanionStore();

class CompanionStore extends ChangeNotifier {
  Familiar? selected;
  Set<String> _owned = {};
  bool unlocked(Familiar pet, SaveData save) => pet.available(save, _owned);
  final _ids = Familiar.values
      .map((e) => e.product)
      .whereType<String>()
      .toSet();
  final products = <String, ProductDetails>{};
  String message = '';
  bool busy = false;
  SharedPreferences? _prefs;
  InAppPurchase? _play;
  Future<void> start(SaveData save) async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _owned = _prefs!.getStringList('pet.owned')?.toSet() ?? {};
      final choice = _prefs!.getString('pet.choice') ?? 'pip';
      selected = Familiar.values
          .where((p) => p.name == choice && unlocked(p, save))
          .firstOrNull;
      notifyListeners();
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
      _play = InAppPurchase.instance;
      _play!.purchaseStream.listen((events) {
        for (final e in events.where((e) => _ids.contains(e.productID))) {
          busy = false;
          if (e.status == PurchaseStatus.pending) {
            message = 'Awaiting payment';
          } else if (e.status == PurchaseStatus.canceled) {
            message = 'Purchase cancelled';
          } else if (e.status == PurchaseStatus.error) {
            message = 'Purchase failed. Try again.';
          } else {
            unawaited(refresh());
          }
        }
        notifyListeners();
      }, onError: (_) => _unavailable());
      await refresh();
    } catch (_) {
      _unavailable();
    }
  }

  void _unavailable() {
    busy = false;
    message = 'Play unavailable. Retry with Restore.';
    notifyListeners();
  }

  Future<void> equip(Familiar? pet, SaveData save) async {
    if (pet != null && !unlocked(pet, save)) return;
    selected = pet;
    notifyListeners();
    await _prefs?.setString('pet.choice', pet?.name ?? 'none');
  }

  Future<void> refresh() async {
    final play = _play;
    if (play == null || busy) return;
    busy = true;
    notifyListeners();
    try {
      if (!await play.isAvailable()) {
        _unavailable();
        return;
      }
      final result = await play
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
          .queryPastPurchases();
      if (result.error != null) {
        _unavailable();
        return;
      }
      final confirmed = result.pastPurchases
          .where(
            (p) =>
                _ids.contains(p.productID) &&
                p.status == PurchaseStatus.purchased &&
                p.verificationData.serverVerificationData.isNotEmpty,
          )
          .toList();
      _owned = confirmed.map((p) => p.productID).toSet();
      if (selected?.product != null && !_owned.contains(selected!.product)) {
        selected = null;
      }
      if (!await _prefs!.setStringList('pet.owned', _owned.toList())) {
        _unavailable();
        return;
      }
      for (final p in confirmed) {
        if (p.pendingCompletePurchase) await play.completePurchase(p);
      }
      final catalog = await play.queryProductDetails(_ids);
      products
        ..clear()
        ..addEntries(catalog.productDetails.map((p) => MapEntry(p.id, p)));
      message = products.isEmpty
          ? 'Paid companions unavailable'
          : 'Purchases synced';
    } catch (_) {
      _unavailable();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> buy(Familiar pet) async {
    final item = products[pet.product];
    if (busy || item == null || _owned.contains(item.id)) return;
    busy = true;
    notifyListeners();
    try {
      if (!await _play!.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: item),
      )) {
        _unavailable();
      }
    } catch (_) {
      _unavailable();
    }
  }
}
