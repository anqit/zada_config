import 'package:zada_config/zada_config.dart';

class Server(final String host);

@ConfigSchema()
Future<Server> fetchServer(String host) async => Server(host);

@ConfigSchema()
(String, int) pair(String host, int port) => (host, port);
