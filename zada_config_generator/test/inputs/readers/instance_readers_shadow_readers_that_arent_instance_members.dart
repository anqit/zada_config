import 'package:zada_config/zada_config.dart';

class Location(final String path);

class Mount(final Location at, final int port);

@ConfigReadable()
Location location(String path) => Location(path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);

  @ConfigReadable()
  ConfigReader<int> get ports => ConfigReader.integer;

  @ConfigReadable()
  Mount mount(Location at, int port) => Mount(at, port);
}

@ConfigReadable()
class Site(final Location home, final int port);
