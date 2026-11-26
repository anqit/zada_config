import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int port, [ @ConfigKey.reader('port') final int fallback = 80, ]);
