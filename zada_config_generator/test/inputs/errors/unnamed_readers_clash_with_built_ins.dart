import 'package:zada_config/zada_config.dart';

@ConfigReadable()
final ConfigReader<int> lenientInt = ConfigReader.integer;

@ConfigReadable()
int parsePort(String raw) => int.parse(raw);
