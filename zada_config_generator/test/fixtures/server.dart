import 'package:zada_config/zada_config.dart';

part 'server.g.dart';

@ConfigSchema()
class Server(final String host, final int? port, [ final double timeout = 2.5, ]);

@ConfigSchema()
class Flags({ @ConfigKey('is-on') required final bool on, final Uri? link });
