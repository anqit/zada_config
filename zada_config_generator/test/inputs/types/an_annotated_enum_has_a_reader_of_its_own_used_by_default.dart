import 'package:zada_config/zada_config.dart';

@ConfigReadable()
enum Level { low, high }

@ConfigReadable(name: 'strict')
enum Mode { fast, safe }

@ConfigReadable()
class Uses(final Level level, final List<Level> levels, @ConfigField(reader: 'strict') final Mode mode);
