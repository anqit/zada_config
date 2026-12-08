import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location('$root/$path');

  @ConfigReadable(name: 'port')
  final ConfigReader<int> ports = ConfigReader.integer;
}

@ConfigReadable()
class Uses(final Location at, @ConfigField(reader: 'port') final int port);
