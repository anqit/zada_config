import 'package:zada_config/zada_config.dart';

part 'collections.g.dart';

@ConfigReadable()
class Item(final String name);

@ConfigReadable()
class Inventory(
  final List<Item> items,
  final Map<String, int> counts,
  final List<int?> slots, [
  final Set<String> tags = const {},
  final Iterable<int> sizes = const [],
]);
