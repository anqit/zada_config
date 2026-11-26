import 'package:zada_config/zada_config.dart';

@ConfigSchema()
@ConfigSchema(name: 'strict')
class Server(final int port);
