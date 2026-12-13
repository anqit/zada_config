import 'package:zada_config/zada_config.dart';

import 'durations.dart' as d;
import 'endpoint.dart';
import 'server.dart';

part 'service.g.dart';

@ConfigReadable()
class Service(
  final Server server,
  final Flags flags,
  final Endpoint api,
  final d.Seconds timeout,
  @ConfigName('retry-delay') @ConfigField(reader: 'minutes') final d.Seconds retryDelay,
  final d.Millis? jitter,
  [ @ConfigField(reader: 'url') final Endpoint? auth, @ConfigField(reader: 'port') final int? metricsPort, ]
);
