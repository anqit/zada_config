import 'package:zada_config/zada_config.dart';

class const Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigReadable()
class Uses(final Seconds timeout, [ final Seconds delay = const Seconds(1), ]);
