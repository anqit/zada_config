import 'package:zada_config/zada_config.dart';
import 'readers.dart';

@ConfigSchema(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigSchema()
class Uses(final int value);
