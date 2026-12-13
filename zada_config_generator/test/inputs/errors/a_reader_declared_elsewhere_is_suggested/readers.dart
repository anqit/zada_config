import 'package:zada_config/zada_config.dart';
import 'seconds.dart';

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
