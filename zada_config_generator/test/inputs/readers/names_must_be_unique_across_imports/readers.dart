import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'count')
final ConfigReader<int> two = ConfigReader.integer;
