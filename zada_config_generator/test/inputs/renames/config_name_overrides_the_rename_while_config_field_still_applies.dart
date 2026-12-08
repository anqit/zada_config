import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.snake)
class Server(
  final String hostName,
  @ConfigName('PORT') @ConfigField(defaultValue: 80) final int portNumber,
  @ConfigField(required: true) final String? regionName,
);
