import 'package:zada_config/zada_config.dart';

class Server {
  final String host;
  final int port;
  final Duration timeout;

  Server(this.host, this.port, this.timeout);

  @override
  String toString() => 'Server($host:$port, timeout: $timeout)';
}

final milliseconds = ConfigReader.integer.map((ms) => Duration(milliseconds: ms));

final serverReader = ConfigReader((cursor) => (
  cursor.at('host').read(ConfigReader.string),
  cursor.at('port').read(ConfigReader.integer.withDefault(8080)),
  cursor.at('timeoutMs').read(milliseconds.withDefault(const Duration(seconds: 5))),
).mapN(Server.new));

Future<void> main() async {
  final defaults = ConfigSource.fromJson('''
    { "server": { "host": "localhost", "port": 8080 } }
  ''', 'defaults');

  final production = ConfigSource.fromJson('''
    { "server": { "host": "api.example.com" } }
  ''', 'production');

  final environment = ConfigSource.fromEnvironment(
    { 'PORT': '9000' }, // in a real app, Platform.environment from dart:io
    { 'server.port': 'PORT' },
  );

  final source = defaults.withOverrides([ production, environment ]).at('server');

  switch (await source.read(serverReader)) {
    case Success(result: final server):
      print(server); // Server(api.example.com:9000, timeout: 0:00:05.000000)
    case Failure(:final failures):
      failures.forEach(print);
  }

  final broken = ConfigSource.fromJson('''
    { "server": { "port": "eighty", "timeoutMs": true } }
  ''', 'broken.json').at('server');

  switch (await broken.read(serverReader)) {
    case Success(result: final server):
      print(server);
    case Failure(:final failures):
      // .host: no key "host" at . [json (broken.json) at .server]
      // .port: expected int, found string [json (broken.json) at .server.port]
      // .timeoutMs: expected int, found bool [json (broken.json) at .server.timeoutMs]
      failures.forEach(print);
  }
}
