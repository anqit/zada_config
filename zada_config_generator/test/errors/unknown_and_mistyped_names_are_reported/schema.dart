import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;

@ConfigSchema()
class Uses(
  @ConfigKey.reader('count') final String label,
  @ConfigKey.reader('elsewhere') final int value,
  @ConfigKey.reader('nowhere') final int other,
);
