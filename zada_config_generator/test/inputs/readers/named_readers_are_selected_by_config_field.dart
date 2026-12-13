import 'package:zada_config/zada_config.dart';

class Seconds(final int value);
class Base();
class Derived() extends Base;

@ConfigReadable(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'derived')
ConfigResult<Derived> readDerived(ConfigCursor cursor) => cursor.asInteger().map((_) => Derived());

@ConfigReadable()
class Uses(
  @ConfigName('TIMEOUT') @ConfigField(reader: 'seconds') final Seconds timeout,
  @ConfigField(reader: 'seconds') final Seconds? delay,
  @ConfigField(reader: 'derived') final Base base,
);
