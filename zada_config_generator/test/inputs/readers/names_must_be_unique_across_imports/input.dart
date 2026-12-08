import 'package:zada_config/zada_config.dart';
import 'readers.dart';

@ConfigReadable(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigReadable()
class Uses(final int value);
