import 'package:zada_config/zada_config.dart';

class Server(final String host);

@ConfigReadable()
Server? maybeServer([ String? host ]) => host == null ? null : Server(host);

@ConfigReadable()
class Uses([ final Server? backup ]);
