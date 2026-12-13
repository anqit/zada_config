import 'package:zada_config/zada_config.dart';

class Seconds(final int value);
class Millis(final int value);

@ConfigReadable()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigReadable()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigReadable()
final ConfigReader<Millis> millis = ConfigReader.integer.map(Millis.new);

@ConfigReadable()
class Uses(final Seconds required, final Seconds? optional, final Millis? fallback);
