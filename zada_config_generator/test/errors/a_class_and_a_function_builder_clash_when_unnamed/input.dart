import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Server(final String host);

@ConfigReadable()
Server localServer(int port) => Server('localhost:$port');
