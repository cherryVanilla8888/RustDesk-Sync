import 'dart:convert';
import 'dart:io';

import '../lib/models/favorite_transfer.dart';

void check(bool condition) {
  if (!condition) throw StateError('Favorite transfer check failed');
}

Future<void> main() async {
  final entries = {'001234567': 'Ufficio – 🖥️', 'studio_1': ''};
  final data = encodeFavorites(entries);
  final doc = jsonDecode(data);
  check(doc.keys.join(',') == 'version,favorites');
  for (final row in doc['favorites']) {
    check(row.keys.join(',') == 'id,name');
  }
  check(jsonEncode(decodeFavorites(data)) == jsonEncode(entries));
  final local = {'001234567': 'Locale', '222333444': 'Mac'};
  local.addAll(newFavorites(local.keys, entries));
  check(local.length == 3 && local['001234567'] == 'Locale');
  check(newFavorites(local.keys, entries).isEmpty);
  for (final invalid in [
    '{}',
    '[]',
    '{',
    data.replaceFirst('"version": 1', '"version": 2'),
    data.replaceFirst('studio_1', '001234567'),
    data.replaceFirst('studio_1', '../hello'),
    data.replaceFirst('studio_1', '123@server'),
    data.replaceFirst('"name"', '"password": "secret", "name"'),
    data.replaceFirst('"name"', '"hash"'),
    data.replaceFirst('"studio_1"', '42'),
    data.replaceFirst('studio_1', 'A' * 257),
    data.replaceFirst('Ufficio', r'\u0000'),
  ]) {
    try {
      decodeFavorites(invalid);
      throw StateError('Invalid input accepted');
    } on FormatException {
      continue;
    }
  }
  final temp = await Directory.systemTemp.createTemp('favorites-');
  try {
    final file = File('${temp.path}/favorites.json');
    await file.writeAsString(data);
    check((await readFavorites(file))['001234567'] == entries['001234567']);
    await file.writeAsString(data.padRight(maxBytes + 1));
    try {
      await readFavorites(file);
      throw StateError('Oversize input accepted');
    } on FormatException {
      print('OK: schema, round trip, merge, validation, file size');
    }
  } finally {
    await temp.delete(recursive: true);
  }
}
