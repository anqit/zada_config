import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.snake)
class Server(final String hostName, @ConfigName('host_name') final String alias);
