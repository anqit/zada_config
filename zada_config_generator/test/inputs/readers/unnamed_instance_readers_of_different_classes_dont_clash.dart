import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);
}

class Mirrors(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);
}
