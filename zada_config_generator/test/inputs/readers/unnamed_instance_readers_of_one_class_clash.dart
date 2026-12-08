import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location('$root/$path');

  @ConfigReadable()
  ConfigReader<Location> get locations => ConfigReader.string.map(Location.new);
}
