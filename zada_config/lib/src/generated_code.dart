import 'package:collection/collection.dart';

/// Used by generated code, not meant to be called by hand: the map of [entries], each a label for messages, a key and
/// a value, for `ConfigReader.choice`, `tagged` or `taggedBy` when their keys are computed. Throws an [ArgumentError]
/// listing the [$repeatedKeys] when there are any.
Map<String, A> $distinctKeys<A>(List<(String, String, A)> entries) {
  final repeated = $repeatedKeys([ for (final (label, key, _) in entries) (label, key) ]);
  if (repeated.isNotEmpty) {
    throw ArgumentError('keys must be distinct: ${repeated.join(', ')}');
  }
  return { for (final (_, key, value) in entries) key: value };
}

/// Used by generated code and the generator, not meant to be called by hand: each key shared by more than one of
/// [entries], each a label and a key, described with the labels that share it: `'a' (one, three)`.
List<String> $repeatedKeys(List<(String, String)> entries) => [
  for (final MapEntry(:key, :value) in entries.groupListsBy((entry) => entry.$2).entries)
    if (value.length > 1) "'$key' (${value.map((entry) => entry.$1).join(', ')})",
];
