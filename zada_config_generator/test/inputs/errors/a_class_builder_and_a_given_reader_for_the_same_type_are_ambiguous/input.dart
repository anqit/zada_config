import 'package:zada_config/zada_config.dart';
import 'readers.dart';

@ConfigReadable()
class Inner(final int value);

@ConfigReadable()
class Outer(final Inner inner);
