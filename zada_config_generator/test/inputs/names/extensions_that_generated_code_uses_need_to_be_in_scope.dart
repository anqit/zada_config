import 'package:zada_config/zada_config.dart' show ConfigReader, ConfigReadable;

@ConfigReadable()
class Server([ final int port = 80, ]);
