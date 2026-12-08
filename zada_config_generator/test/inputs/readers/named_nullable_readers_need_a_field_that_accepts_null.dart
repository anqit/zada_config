import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigReadable()
class Uses(@ConfigField(reader: 'port') final int port, [ @ConfigField(reader: 'port') final int fallback = 80, ]);
