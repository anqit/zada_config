import 'package:zada_config/zada_config.dart' show ConfigReader, ConfigSchema;

@ConfigSchema()
class Server([ final int port = 80, ]);
