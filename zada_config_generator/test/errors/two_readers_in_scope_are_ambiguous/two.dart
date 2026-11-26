import 'package:zada_config/zada_config.dart';
import 'schema.dart';

@ConfigSchema()
final ConfigReader<Seconds> two = ConfigReader.integer.map(Seconds.new);
