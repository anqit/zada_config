
import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
