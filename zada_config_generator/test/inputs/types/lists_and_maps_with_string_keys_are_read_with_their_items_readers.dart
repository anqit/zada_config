import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Server(final String host);

@ConfigReadable()
class Fleet(
  final List<Server> servers,
  final Map<String, Server> byName,
  final List<int?> ports,
  final List<List<String>> groups,
  final List<String>? tags,
  [ final Map<String, double> weights = const {}, ]
);
