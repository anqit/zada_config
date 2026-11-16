import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigSchema(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'millis')
final ConfigReader<Seconds> millisReader = ConfigReader.integer.map((ms) => Seconds(ms ~/ 1000));

@ConfigSchema()
class Uses(final Seconds timeout);
