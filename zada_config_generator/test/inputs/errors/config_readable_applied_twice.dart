import 'package:zada_config/zada_config.dart';

@ConfigReadable()
@ConfigReadable(name: 'strict')
class Server(final int port);
