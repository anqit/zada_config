import 'package:zada_config/zada_config.dart';

@ConfigSchema()
final ConfigReader<int> lenientInt = ConfigReader.integer;

@ConfigSchema()
int parsePort(String raw) => int.parse(raw);
