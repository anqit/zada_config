import 'package:zada_config/zada_config.dart';

class Server(final String host, final int port);

@ConfigReadable()
Server localServer(int port) => Server('localhost', port);

class Servers {
  @ConfigReadable(name: 'remote')
  static Server remote(String host, int port) => Server(host, port);
}

@ConfigReadable()
class Uses(final Server local, @ConfigField(reader: 'remote') final Server remote);
