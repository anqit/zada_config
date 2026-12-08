import 'package:zada_config/zada_config.dart';

@ConfigReadable()
abstract class Server {
  const Server._();

  const factory Server(String host) = _Server;

  String get host;
}

class _Server extends Server {
  const _Server(this.host) : super._();

  @override
  final String host;
}
