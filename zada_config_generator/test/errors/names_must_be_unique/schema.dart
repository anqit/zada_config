import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigSchema(name: 'count')
final ConfigReader<String> two = ConfigReader.string;
