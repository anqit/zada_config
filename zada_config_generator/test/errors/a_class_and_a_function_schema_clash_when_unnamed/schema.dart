import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Server(final String host);

@ConfigSchema()
Server localServer(int port) => Server('localhost:$port');
