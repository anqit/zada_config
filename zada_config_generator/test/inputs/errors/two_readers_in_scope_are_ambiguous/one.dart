import 'package:zada_config/zada_config.dart';
import 'input.dart';

@ConfigReadable()
final ConfigReader<Seconds> one = ConfigReader.integer.map(Seconds.new);
