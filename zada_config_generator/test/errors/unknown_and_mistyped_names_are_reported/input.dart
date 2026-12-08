import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;

@ConfigReadable()
class Uses(
  @ConfigField(reader: 'count') final String label,
  @ConfigField(reader: 'elsewhere') final int value,
  @ConfigField(reader: 'nowhere') final int other,
);
