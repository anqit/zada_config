import 'package:zada_config/zada_config.dart';
import 'inner.dart';

@ConfigReadable()
class Outer(final Inner inner, final Later later);

@ConfigReadable()
class Later(final int value);
