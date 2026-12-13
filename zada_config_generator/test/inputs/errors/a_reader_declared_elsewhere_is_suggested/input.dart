import 'package:zada_config/zada_config.dart';
import 'seconds.dart';

@ConfigReadable()
class Uses(final Seconds timeout, final Object other);
