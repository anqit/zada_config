import 'package:zada_config/zada_config.dart';
import 'readers.dart' as r;

@ConfigReadable()
class Uses(final r.Seconds timeout);
