import 'package:zada_config/zada_config.dart';

import 'durations.dart' as d;
import 'endpoint.dart';
import 'server.dart';

part 'service.g.dart';

@ConfigSchema()
class Service(
  final Server server,
  final Flags flags,
  final Endpoint api,
  @ConfigKey.reader('url') final Endpoint? auth,
  final d.Seconds timeout,
  @ConfigKey('retry-delay', reader: 'minutes') final d.Seconds retryDelay,
  final d.Millis? jitter,
  [ @ConfigKey.reader('port') final int? metricsPort, ]
);
