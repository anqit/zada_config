import 'package:zada_config/zada_config.dart';

part 'collections.g.dart';

@ConfigSchema()
class Item(final String name);

@ConfigSchema()
class Inventory(
  final List<Item> items,
  final Map<String, int> counts,
  final List<int?> slots, [
  final Set<String> tags = const {},
  final Iterable<int> sizes = const [],
]);
