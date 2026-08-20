import 'dart:async';

import '../../../core/logging/app_logger.dart';
import '../domain/member.dart';

final _log = AppLogger.instance;

class MemberNotFoundException implements Exception {
  MemberNotFoundException(this.query);
  final String query;
  @override
  String toString() => 'Member not found for "$query"';
}

class MemberLookupException implements Exception {
  MemberLookupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Looks up a club member by phone or member ID.
///
/// Currently mocked against [_demoMembers] (keyed by normalized phone). Any
/// other input resolves to [MemberNotFoundException]. Replace [lookup] with a
/// real HTTP call when the backend endpoint is ready.
class MemberService {
  MemberService();

  static const Duration _mockDelay = Duration(milliseconds: 800);

  static String _normalize(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-()]'), '');

  /// Demo directory keyed by normalized phone. Benefit labels/descriptions are
  /// intentionally empty: the UI looks up translated copy from l10n via the
  /// benefit `code` and the member `tier`.
  static const Map<String, Member> _demoMembers = {
    '0543383969': Member(
      id: 'M-0001',
      fullName: 'Yuri',
      phone: '0543383969',
      email: 'yuri@example.com',
      tier: 'gold',
      points: 1280,
      discountPct: 5,
      benefits: [
        MemberBenefit(code: 'member_discount', label: ''),
        MemberBenefit(code: 'birthday_gift', label: ''),
        MemberBenefit(code: 'early_access', label: ''),
      ],
    ),
    '0545555555': Member(
      id: 'M-0002',
      fullName: 'Maya Levi',
      phone: '0545555555',
      email: 'maya@example.com',
      tier: 'platinum',
      points: 3450,
      discountPct: 10,
      benefits: [
        MemberBenefit(code: 'member_discount', label: ''),
        MemberBenefit(code: 'birthday_gift', label: ''),
        MemberBenefit(code: 'early_access', label: ''),
        MemberBenefit(code: 'free_alterations', label: ''),
      ],
    ),
    '0544444444': Member(
      id: 'M-0003',
      fullName: 'Daniel Cohen',
      phone: '0544444444',
      email: 'daniel@example.com',
      tier: 'silver',
      points: 620,
      discountPct: 3,
      benefits: [
        MemberBenefit(code: 'member_discount', label: ''),
        MemberBenefit(code: 'birthday_gift', label: ''),
      ],
    ),
  };

  Future<Member> lookup(String query) async {
    final normalized = _normalize(query);
    _log.i('MemberService.lookup query="$normalized"');

    await Future<void>.delayed(_mockDelay);

    final member = _demoMembers[normalized];
    if (member != null) return member;

    throw MemberNotFoundException(normalized);
  }
}
