import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

class Millis(final int value);

@ConfigSchema()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'minutes')
ConfigReader<Seconds> minutes() => ConfigReader.integer.map((m) => Seconds(m * 60));

abstract final class Readers {
  @ConfigSchema()
  static ConfigResult<Millis> millis(ConfigCursor cursor) => cursor.asInteger().map(Millis.new);

  @ConfigSchema(name: 'port')
  static ConfigReader<int?> get optionalPort => ConfigReader.integer.map((p) => p == 0 ? null : p);
}
