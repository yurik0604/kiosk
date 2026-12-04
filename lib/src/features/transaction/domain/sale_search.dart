/// One search box finds a sale by receipt number, phone, reference — or by a
/// sold tag's EPC. An EPC is told apart by its shape: hex, at least 96 bits
/// (24 characters). Receipt numbers (`K12-…`) and phones never look like one.
bool looksLikeEpc(String term) => _epc.hasMatch(term.trim());

final _epc = RegExp(r'^[0-9A-Fa-f]{24,}$');
