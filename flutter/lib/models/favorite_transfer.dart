import 'dart:convert';
import 'dart:io';

const importedNamesKey = 'imported-favorite-names-v1';
const maxBytes = 1024 * 1024;
final _id = RegExp(r'^(?:[0-9]{1,16}|[a-zA-Z][a-zA-Z0-9_-]{5,15})$');
final _controls = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');

void _check(String id, String name) {
  if (!_id.hasMatch(id) || name.length > 256 || _controls.hasMatch(name)) {
    throw const FormatException();
  }
}

// Never serialize a Peer. It may contain credentials, hashes and RDP settings.
String encodeFavorites(Map<String, String> names) {
  names.forEach(_check);
  final data = const JsonEncoder.withIndent('  ').convert({
    'version': 1,
    'favorites': [
      for (final entry in names.entries) {'id': entry.key, 'name': entry.value},
    ],
  });
  if (utf8.encode(data).length > maxBytes) throw const FormatException();
  return data;
}

Map<String, String> decodeFavorites(String data) {
  final doc = jsonDecode(data);
  if (doc is! Map ||
      doc.length != 2 ||
      doc['version'] is! int ||
      doc['version'] != 1 ||
      doc['favorites'] is! List) {
    throw const FormatException();
  }
  final names = <String, String>{};
  for (final row in doc['favorites']) {
    if (row is! Map ||
        row.length != 2 ||
        row['id'] is! String ||
        row['name'] is! String) {
      throw const FormatException();
    }
    final String id = row['id'];
    final String name = row['name'];
    _check(id, name);
    if (names.containsKey(id)) throw const FormatException();
    names[id] = name;
  }
  return names;
}

Future<Map<String, String>> readFavorites(File file) async {
  final bytes = await file.openRead(0, maxBytes + 1).expand((b) => b).toList();
  if (bytes.length > maxBytes) throw const FormatException();
  return decodeFavorites(utf8.decode(bytes));
}

Map<String, String> newFavorites(
  Iterable<String> existing,
  Map<String, String> incoming,
) {
  final known = existing.toSet();
  return Map.of(incoming)..removeWhere((id, _) => known.contains(id));
}
