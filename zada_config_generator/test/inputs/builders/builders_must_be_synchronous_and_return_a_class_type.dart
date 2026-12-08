import 'package:zada_config/zada_config.dart';

class Server(final String host);

@ConfigReadable()
Future<Server> fetchServer(String host) async => Server(host);

@ConfigReadable()
(String, int) pair(String host, int port) => (host, port);
