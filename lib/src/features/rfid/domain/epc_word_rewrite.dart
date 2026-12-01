/// One group of a bulk EPC rewrite: every tag whose EPC word (at the rewrite's
/// word pointer) equals [match] gets [data] written there — all matching tags
/// in one parallel pass. Both are one 16-bit word as 4 hex chars.
class EpcWordRewrite {
  const EpcWordRewrite({required this.match, required this.data});

  final String match;
  final String data;

  Map<String, dynamic> toChannelMap() => {'match': match, 'data': data};

  @override
  bool operator ==(Object other) =>
      other is EpcWordRewrite && other.match == match && other.data == data;

  @override
  int get hashCode => Object.hash(match, data);

  @override
  String toString() => 'EpcWordRewrite($match → $data)';
}
