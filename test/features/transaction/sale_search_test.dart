import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kiosk/src/features/transaction/data/remote_sales_controller.dart';
import 'package:kiosk/src/features/transaction/data/sales_history_api.dart';
import 'package:kiosk/src/features/transaction/domain/sale_search.dart';

void main() {
  group('looksLikeEpc', () {
    test('a tag EPC (hex, 96 bits and up) is searched as an EPC', () {
      expect(looksLikeEpc('E2801190A5020068D7C1AB12'), isTrue);
      expect(looksLikeEpc(' e2801190a5020068d7c1ab12 '), isTrue);
      expect(
        looksLikeEpc(
          '3034257BF7194E4000001A85'
          '00000000',
        ),
        isTrue,
      );
    });

    test('receipt numbers, phones and short references are not', () {
      for (final term in [
        'K12-0000042',
        '0505588585',
        'A6F0C1D2',
        'E2801190A5020068D7C1', // too short for a tag
        'E2801190A5020068D7C1AB1G', // not hex
        '',
      ]) {
        expect(looksLikeEpc(term), isFalse, reason: term);
      }
    });
  });

  group('server search', () {
    late List<Uri> asked;
    late ProviderContainer container;

    setUp(() {
      asked = [];
      container = ProviderContainer(
        overrides: [
          salesHistoryApiProvider.overrideWithValue(
            SalesHistoryApi(
              get: (path) async {
                asked.add(Uri.parse(path));
                return http.Response(
                  jsonEncode({'next': null, 'results': []}),
                  200,
                );
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    test('an EPC in the search box filters by the sold tag', () async {
      final controller = container.read(remoteSalesControllerProvider.notifier);
      await controller.setQuery('E2801190A5020068D7C1AB12');
      expect(asked.last.queryParameters['epc'], 'E2801190A5020068D7C1AB12');
      expect(asked.last.queryParameters.containsKey('search'), isFalse);

      await controller.setQuery('K1-0000002');
      expect(asked.last.queryParameters['search'], 'K1-0000002');
      expect(asked.last.queryParameters.containsKey('epc'), isFalse);
    });
  });
}
