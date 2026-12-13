import 'package:zada_config/zada_config.dart';
import 'modes.dart' as m;

enum Level { low, high }

@ConfigReadable()
class Uses(final Level level, final m.Mode mode, final List<Level> levels, [ final Level? fallback, ]);
