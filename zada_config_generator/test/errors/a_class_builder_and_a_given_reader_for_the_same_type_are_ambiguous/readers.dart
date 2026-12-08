import 'package:zada_config/zada_config.dart';
import 'input.dart';

@ConfigReadable()
final ConfigReader<Inner> innerReader = ConfigReader.integer.map(Inner.new);
