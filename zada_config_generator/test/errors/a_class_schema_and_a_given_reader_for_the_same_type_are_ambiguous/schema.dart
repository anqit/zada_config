import 'package:zada_config/zada_config.dart';
import 'readers.dart';

@ConfigSchema()
class Inner(final int value);

@ConfigSchema()
class Outer(final Inner inner);
