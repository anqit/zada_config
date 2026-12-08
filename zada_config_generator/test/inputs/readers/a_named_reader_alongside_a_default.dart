import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'millis')
final ConfigReader<Seconds> millisReader = ConfigReader.integer.map((ms) => Seconds(ms ~/ 1000));

@ConfigReadable()
class Uses(final Seconds timeout, @ConfigField(reader: 'millis') final Seconds delay);
