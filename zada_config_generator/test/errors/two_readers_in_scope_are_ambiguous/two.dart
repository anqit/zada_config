import 'package:zada_config/zada_config.dart';
import 'input.dart';

@ConfigReadable()
final ConfigReader<Seconds> two = ConfigReader.integer.map(Seconds.new);
