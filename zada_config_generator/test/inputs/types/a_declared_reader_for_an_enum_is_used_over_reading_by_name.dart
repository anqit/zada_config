import 'package:zada_config/zada_config.dart';

enum Level { low, high }

@ConfigReadable()
final ConfigReader<Level> levelReader = ConfigReader.integer.map((i) => Level.values[i]);

@ConfigReadable()
class Uses(final Level level);
