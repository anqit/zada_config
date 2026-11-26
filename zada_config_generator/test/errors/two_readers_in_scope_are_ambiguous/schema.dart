import 'package:zada_config/zada_config.dart';
import 'one.dart';
import 'two.dart';

class Seconds(final int value);

@ConfigSchema()
class Uses(final Seconds timeout);
