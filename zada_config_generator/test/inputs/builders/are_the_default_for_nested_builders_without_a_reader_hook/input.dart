import 'package:zada_config/zada_config.dart';
import 'inner.dart' as i;

@ConfigReadable()
class _Local(final int value);

@ConfigReadable()
class Outer(final i.Inner inner, final _Local local);
