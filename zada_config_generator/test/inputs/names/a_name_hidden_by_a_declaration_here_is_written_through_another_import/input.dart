import 'package:zada_config/zada_config.dart';
import 'readers.dart';
import 'readers.dart' as r;

final secondsReader = 0;

@ConfigReadable()
class Uses(final Seconds timeout);
