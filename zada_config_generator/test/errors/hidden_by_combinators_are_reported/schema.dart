import 'package:zada_config/zada_config.dart';
import 'inner.dart' show Inner;
import 'barrel.dart';

@ConfigSchema()
class Outer(final Inner inner, final Other other);
