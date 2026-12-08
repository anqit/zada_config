import 'package:collection/collection.dart';

/// Used by generated code, not meant to be called by hand: the map of [entries], each a label for messages, a key and
/// a value, for `ConfigReader.choice`, `tagged` or `taggedBy` when their keys are computed. Throws an [ArgumentError]
/// naming every key that more than one entry has, with the labels of the entries that share it.
Map<String, A> $distinctKeys<A>(List<(String, String, A)> entries) {
  final repeated = [
    for (final MapEntry(:key, :value) in entries.groupListsBy((entry) => entry.$2).entries)
      if (value.length > 1) "'$key' (${value.map((entry) => entry.$1).join(', ')})",
  ];
  if (repeated.isNotEmpty) {
    throw ArgumentError('keys must be distinct: ${repeated.join(', ')}');
  }
  return { for (final (_, key, value) in entries) key: value };
}
