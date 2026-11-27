import 'package:zada_config/zada_config.dart';

class Location(final String path);

@ConfigSchema()
Location location(String path) => Location(path);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location('$root/$path');
}
