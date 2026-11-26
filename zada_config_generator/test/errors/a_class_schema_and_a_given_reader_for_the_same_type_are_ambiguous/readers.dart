import 'package:zada_config/zada_config.dart';
import 'schema.dart';

@ConfigSchema()
final ConfigReader<Inner> innerReader = ConfigReader.integer.map(Inner.new);
