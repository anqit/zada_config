import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigReadable(name: 'count')
final ConfigReader<String> two = ConfigReader.string;
