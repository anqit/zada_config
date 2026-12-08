import 'package:zada_config/zada_config.dart';
import 'one.dart';
import 'two.dart';

class Seconds(final int value);

@ConfigReadable()
class Uses(final Seconds timeout);
