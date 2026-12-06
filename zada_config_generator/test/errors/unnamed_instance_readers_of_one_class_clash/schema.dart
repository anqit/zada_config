import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location('$root/$path');

  @ConfigSchema()
  ConfigReader<Location> get locations => ConfigReader.string.map(Location.new);
}
