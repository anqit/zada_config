import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner(final int value);

@ConfigReadable()
final ConfigReader<Inner> innerReader = ConfigReader.integer.map(Inner.new);
