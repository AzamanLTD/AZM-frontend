/// Only the server assigns a handle to a person. Missing means legacy text.
/// Empty or malformed bindings must never fall back to a new handle owner.
Map<String, int>? groupMentionBindings(Object? metadata) {
  if (metadata is! Map || !metadata.containsKey('mentionsV1')) return null;
  final rows = metadata['mentionsV1'];
  if (rows is! List || rows.length > 50) return const {};
  final result = <String, int>{};
  for (final row in rows) {
    if (row is! Map) return const {};
    final id = row['userId'];
    final handle = row['handle'];
    if (id is! int ||
        id <= 0 ||
        handle is! String ||
        !_valid.hasMatch(handle) ||
        result.containsKey('@$handle')) {
      return const {};
    }
    result['@$handle'] = id;
  }
  return result;
}

final _valid = RegExp(r'^[a-z0-9_]{3,30}$');

const _before = r'''(^|[\s(\[{"'])''';
const _after = r'''(?=$|[\s,!?;:)"'}\]]|\.(?=\s|$))''';
final groupMentionToken = RegExp('$_before@([A-Za-z0-9_]{3,30})$_after');
final groupDraftToken = RegExp('$_before@([A-Za-z0-9_]{0,30})$_after');
