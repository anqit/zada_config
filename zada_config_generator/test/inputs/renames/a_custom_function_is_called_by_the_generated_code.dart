import 'package:zada_config/zada_config.dart';

String upper(String name) => name.toUpperCase();

abstract final class Names {
  static String lower(String name) => name.toLowerCase();
}

@ConfigReadable(rename: KeyMapper.of(upper))
class Server(final String hostName);

@ConfigReadable(rename: KeyMapper.of(Names.lower))
Client client(String baseUrl) => Client(baseUrl);

class Client(final String baseUrl);
