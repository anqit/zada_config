
import 'package:zada_config/zada_config.dart';

class Inner(final int value) {
  @ConfigReadable(name: 'compact')
  Inner.compact(String value) : this(int.parse(value));
}
