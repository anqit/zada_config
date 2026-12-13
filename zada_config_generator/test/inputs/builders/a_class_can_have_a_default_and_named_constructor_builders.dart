import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Endpoint(final String host, final int port) {
  @ConfigReadable(name: 'url')
  Endpoint.parse(String url) : this(Uri.parse(url).host, Uri.parse(url).port);
}

@ConfigReadable()
class Uses(final Endpoint api, @ConfigField(reader: 'url') final Endpoint? auth);
