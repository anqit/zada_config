import 'package:zada_config/zada_config.dart';

part 'instances.g.dart';

class Location(final String path);

class Mount(final Location at, final int port);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location('$root/$path');

  @ConfigSchema(name: 'port')
  ConfigReader<int> get ports => ConfigReader.integer;

  @ConfigSchema()
  Mount mount(Location at, @ConfigKey.reader('port') int port) => Mount(at, port);
}

class Shelf<T extends Object>(final ConfigReader<T> items, final List<T> stock) {
  @ConfigSchema()
  ConfigReader<T> get item => items;

  @ConfigSchema()
  Shelf<T> restock(T first, T? spare, List<T> rest) => Shelf(items, [ first, ?spare, ...rest ]);
}
