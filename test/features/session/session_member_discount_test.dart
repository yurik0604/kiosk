import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/member/data/member_controller.dart';
import 'package:kiosk/src/features/member/domain/member.dart';
import 'package:kiosk/src/features/session/data/session_controller.dart';
import 'package:kiosk/src/features/session/domain/cart_item.dart';

void main() {
  CartItem line(String id, double price) => CartItem(
    lineId: id,
    item: CatalogItem(barcode: id, price: price),
  );

  test('member discount is rounded per line to whole agorot', () {
    final state = SessionState(
      items: [line('a', 89.9), line('b', 34.9), line('c', 49.9)],
      memberDiscountPct: 5,
    );
    // 4.495 → 4.50, 1.745 → 1.75, 2.495 → 2.50 (half away from zero).
    expect(state.memberSavingsFor(state.items[0]), 4.5);
    expect(state.memberSavingsFor(state.items[1]), 1.75);
    expect(state.memberSavingsFor(state.items[2]), 2.5);
    expect(state.memberDiscountAmount, closeTo(8.75, 1e-9));
    // The charged total is a whole number of agorot.
    final totalMinor = state.total * 100;
    expect((totalMinor - totalMinor.round()).abs(), lessThan(1e-6));
    expect(state.total, closeTo(165.95, 1e-9));
  });

  test('no member → no discount', () {
    final state = SessionState(items: [line('a', 89.9)]);
    expect(state.memberSavingsFor(state.items.single), 0);
    expect(state.total, 89.9);
  });

  test('a member added mid-visit reprices the items already in the cart', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final session = container.read(sessionControllerProvider.notifier);
    session.addProduct(CatalogItem(barcode: 'a', price: 100));
    session.addProduct(CatalogItem(barcode: 'b', price: 50));
    expect(container.read(sessionControllerProvider).total, 150);

    container
        .read(memberControllerProvider.notifier)
        .attachManually(
          const Member(
            id: 'M-1',
            fullName: 'Dana',
            phone: '0500000000',
            discountPct: 10,
          ),
        );

    final state = container.read(sessionControllerProvider);
    expect(state.items, hasLength(2));
    expect(state.memberDiscountAmount, closeTo(15, 1e-9));
    expect(state.total, closeTo(135, 1e-9));
  });
}
