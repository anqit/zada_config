import 'package:zada_config/zada_config.dart';

class Server(final String host);

extension on Server {
  @ConfigSchema()
  static Server make(String host) => Server(host);
}
