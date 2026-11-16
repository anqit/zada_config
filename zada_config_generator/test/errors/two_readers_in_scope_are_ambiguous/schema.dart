import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds> one = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
final ConfigReader<Seconds> two = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
class Uses(final Seconds timeout);
