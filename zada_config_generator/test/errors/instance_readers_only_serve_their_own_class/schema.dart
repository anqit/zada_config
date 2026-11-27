import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location('$root/$path');

  @ConfigSchema(name: 'port')
  final ConfigReader<int> ports = ConfigReader.integer;
}

@ConfigSchema()
class Uses(final Location at, @ConfigKey.reader('port') final int port);
