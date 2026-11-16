import 'package:zada_config/zada_config.dart';

part 'endpoint.g.dart';

@ConfigSchema()
class Endpoint(final String host, final int port) {
  @ConfigSchema(name: 'url')
  Endpoint.parse(String url) : this(Uri.parse(url).host, Uri.parse(url).port);
}
