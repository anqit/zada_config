import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.kebab)
class Server(final String hostName, @ConfigName('PORT') final int portNumber);
