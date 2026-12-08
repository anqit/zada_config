import 'package:zada_config/zada_config.dart';

@ConfigSchema(rename: KeyMapper.snake)
class Server(final String hostName, @ConfigKey('host_name') final String alias);
