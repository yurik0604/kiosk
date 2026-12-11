import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_item.dart';
import '../../member/data/current_shopper_controller.dart';
import '../../member/data/member_controller.dart';
import '../domain/cart_item.dart';
import '../domain/shopping_bag.dart';
import 'shopping_bags_provider.dart';

class SessionState {
  const SessionState({
    this.items = const [],
    this.memberDiscountPct = 0,
    this.startedAt,
  });

  final List<CartItem> items;

  /// Flat percentage discount granted by an attached club member. 0 if no
  /// member is attached. Re-applied to every line at totalling time.
  final double memberDiscountPct;

  /// When the shopping session effectively began — stamped when the first item
  /// enters the cart. Used to compute the transaction's session duration.
  /// Null until the cart is first populated.
  final DateTime? startedAt;

  int get itemCount => items.length;

  /// Whether the member discount can be applied to this specific line.
  /// The catalog has no per-item sale concept, so every line is eligible.
  bool isMemberEligible(CartItem item) => memberDiscountPct > 0;

  /// Per-line member savings (0 when no member is attached), rounded half-up to
  /// whole minor units (agorot) so the amount charged, the cart, the receipt
  /// and the ERP invoice all add up to exactly the same total.
  double memberSavingsFor(CartItem item) => isMemberEligible(item)
      ? ((item.lineTotal * 100).round() * memberDiscountPct / 100).round() /
            100.0
      : 0.0;

  /// Per-line price after the member discount.
  double effectivePriceFor(CartItem item) =>
      item.lineTotal - memberSavingsFor(item);

  /// Sum of line prices before the member discount is applied.
  double get subtotalBeforeMemberDiscount =>
      items.fold(0.0, (sum, item) => sum + item.lineTotal);

  /// Absolute amount removed by the member discount on this session.
  double get memberDiscountAmount =>
      items.fold(0.0, (sum, item) => sum + memberSavingsFor(item));

  bool get hasMemberDiscount =>
      memberDiscountPct > 0 && memberDiscountAmount > 0.005;

  /// Final amount the customer pays (post-member-discount).
  double get total => subtotalBeforeMemberDiscount - memberDiscountAmount;

  double get savings => memberDiscountAmount;
  bool get hasSavings => savings > 0.005;
  bool get isEmpty => items.isEmpty;

  /// Total number of shopping-bag line items currently in the cart, across
  /// all bag types.
  int get bagCount => items.where((i) => i.isBag).length;

  /// Number of bag line items in the cart for one bag type's barcode.
  int countOfBagBarcode(String barcode) =>
      items.where((i) => i.isBag && i.item.barcode == barcode).length;

  SessionState copyWith({
    List<CartItem>? items,
    double? memberDiscountPct,
    DateTime? startedAt,
  }) => SessionState(
    items: items ?? this.items,
    memberDiscountPct: memberDiscountPct ?? this.memberDiscountPct,
    startedAt: startedAt ?? this.startedAt,
  );
}

/// What a barcode scan did to the cart (see [SessionController.addByBarcode]).
enum BarcodeScanOutcome {
  /// A catalog item was added as one line.
  added,

  /// One of the kiosk's shopping bags was added.
  bagAdded,

  /// No catalog item or bag has this barcode; the cart is unchanged.
  notFound,
}

class SessionController extends Notifier<SessionState> {
  int _seq = 0;

  /// Maps a physical tag's EPC to the cart line it created, so repeat reads of
  /// the same tag (which the reader emits many times per second while the tag
  /// is in the field) don't create duplicate lines. Cleared on [reset] and
  /// pruned when the corresponding line is removed.
  final Map<String, String> _epcToLineId = {};

  @override
  SessionState build() {
    // Mirror the attached member's flat discount into the session totals.
    // Listening here (rather than reading on every getter) keeps the state
    // immutable and ensures dependent UI rebuilds when the member changes.
    ref.listen(memberControllerProvider, (_, next) {
      final pct = next.member?.discountPct ?? 0;
      if (pct != state.memberDiscountPct) {
        state = state.copyWith(memberDiscountPct: pct);
      }
      // Mirror the attached member into the session-scoped current shopper so
      // downstream flows (e.g. receipt delivery) can read member + phone
      // globally without depending on the member lookup UI.
      final member = next.member;
      if (member != null) {
        ref.read(currentShopperProvider.notifier).setMember(member);
      }
    });
    final initialPct =
        ref.read(memberControllerProvider).member?.discountPct ?? 0;
    return SessionState(memberDiscountPct: initialPct);
  }

  void addProduct(CatalogItem item) => _addLine(item);

  void _addLine(CatalogItem item, {bool isBag = false}) {
    _seq += 1;
    final lineId =
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_seq';
    state = state.copyWith(
      items: [
        ...state.items,
        CartItem(lineId: lineId, item: item, isBag: isBag),
      ],
      startedAt: state.startedAt ?? DateTime.now(),
    );
  }

  /// Adds a catalog [item] scanned from an RFID tag identified by [epc].
  ///
  /// Idempotent per EPC: while a given physical tag stays in the reader's
  /// field it is reported repeatedly, but only the first read creates a line.
  /// If the customer later removes that line, [removeItem] drops the EPC
  /// mapping, so a subsequent read of the still-present tag re-adds it.
  void addByEpc(String epc, CatalogItem item) {
    if (_epcToLineId.containsKey(epc)) return; // already in cart — dedup.

    _seq += 1;
    final lineId =
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_seq';
    _epcToLineId[epc] = lineId;
    state = state.copyWith(
      items: [
        ...state.items,
        CartItem(lineId: lineId, item: item, epc: epc),
      ],
      startedAt: state.startedAt ?? DateTime.now(),
    );
  }

  /// Adds the item whose barcode (main or alternate) is [code], one line per
  /// scan — the shopper scans each piece, so a second scan adds a second line.
  ///
  /// A shopping bag's barcode adds that bag: a scan is a deliberate choice,
  /// unlike a tag read, which never adds a bag.
  BarcodeScanOutcome addByBarcode(String code) {
    final barcode = code.trim();
    if (barcode.isEmpty) return BarcodeScanOutcome.notFound;
    final bags = ref.read(shoppingBagsByBarcodeProvider);
    final item = ref.read(catalogRepositoryProvider).findByAnyBarcode(barcode);
    // A kiosk-defined bag isn't in the catalog; a catalog bag may have been
    // scanned by one of its alternate barcodes.
    final bag = bags[barcode] ?? (item == null ? null : bags[item.barcode]);
    if (bag != null) {
      addBag(bag);
      return BarcodeScanOutcome.bagAdded;
    }
    if (item == null) return BarcodeScanOutcome.notFound;
    addProduct(item);
    return BarcodeScanOutcome.added;
  }

  void removeItem(String lineId) {
    // Keep the EPC→line map in sync: if this line came from a tag, drop its
    // mapping so the tag can re-add on the next read.
    _epcToLineId.removeWhere((_, id) => id == lineId);
    state = state.copyWith(
      items: state.items.where((i) => i.lineId != lineId).toList(),
    );
  }

  void reset() {
    _seq = 0;
    _epcToLineId.clear();
    state = const SessionState();
    ref.read(memberControllerProvider.notifier).clear();
    ref.read(currentShopperProvider.notifier).clear();
  }

  void simulateScan() {
    final item = ref
        .read(catalogRepositoryProvider)
        .randomAvailable(exclude: ref.read(shoppingBagBarcodesProvider));
    if (item != null) addProduct(item);
  }

  /// Adds [qty] lines of the shopping [bag] (one of `shoppingBagsProvider`).
  void addBag(ShoppingBag bag, {int qty = 1}) {
    for (var i = 0; i < qty; i++) {
      _addLine(bag.item, isBag: true);
    }
  }

  /// Removes [qty] bag lines of the bag type with [barcode] (most-recently
  /// added first). Stops when no more matching bag lines remain.
  void removeBag(String barcode, {int qty = 1}) {
    if (qty <= 0) return;
    var toRemove = qty;
    final next = <CartItem>[];
    // Walk from the end so we drop the most recent matching line first;
    // matches typical "undo last add" intent.
    for (final item in state.items.reversed) {
      if (toRemove > 0 && item.isBag && item.item.barcode == barcode) {
        toRemove -= 1;
        continue;
      }
      next.add(item);
    }
    state = state.copyWith(items: next.reversed.toList());
  }
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);
