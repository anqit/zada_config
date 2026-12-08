import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Mount(final Location at, final int port, final String host, final int size, final bool flag);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);

  @ConfigReadable(name: 'port')
  final ConfigReader<int> ports = ConfigReader.integer;

  @ConfigReadable(name: 'host')
  ConfigReader<String> get hosts => ConfigReader.string;

  @ConfigReadable(name: 'size')
  ConfigReader<int> sizes() => ConfigReader.integer;

  @ConfigReadable(name: 'flag')
  ConfigResult<bool> flag(ConfigCursor cursor) => cursor.read(ConfigReader.boolean);

  @ConfigReadable()
  Mount mount(
    Location at,
    @ConfigField(reader: 'port') int port,
    @ConfigField(reader: 'host') String host,
    @ConfigField(reader: 'size') int size,
    @ConfigField(reader: 'flag') bool flag,
  ) => Mount(at, port, host, size, flag);
}

@ConfigReadable()
class Other(final int n);
