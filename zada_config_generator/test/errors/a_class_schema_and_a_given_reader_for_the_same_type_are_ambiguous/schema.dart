import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value);

@ConfigSchema()
final ConfigReader<Inner> innerReader = ConfigReader.integer.map(Inner.new);

@ConfigSchema()
class Outer(final Inner inner);
