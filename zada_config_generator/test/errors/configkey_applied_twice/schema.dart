import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Server(@ConfigKey('p') @ConfigKey.reader('r') final int port);
