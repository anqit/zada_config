import 'package:zada_config/zada_config.dart';

part 'server.g.dart';

@ConfigReadable()
class Server(final String host, [ final int? port, final double timeout = 2.5, ]);

@ConfigReadable()
class Flags({ @ConfigName('is-on') required final bool on, final Uri? link });
