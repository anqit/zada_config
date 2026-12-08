import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'count')
class Count(final int value);

@ConfigReadable(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;
