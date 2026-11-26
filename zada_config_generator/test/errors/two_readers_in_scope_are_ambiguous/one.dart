import 'package:zada_config/zada_config.dart';
import 'schema.dart';

@ConfigSchema()
final ConfigReader<Seconds> one = ConfigReader.integer.map(Seconds.new);
