import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds timeout);
