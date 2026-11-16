import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'count')
class Count(final int value);

@ConfigSchema(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;
