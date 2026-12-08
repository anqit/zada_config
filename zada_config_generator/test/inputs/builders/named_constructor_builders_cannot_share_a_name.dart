import 'package:zada_config/zada_config.dart';

class Inner {
  @ConfigReadable(name: 'same')
  Inner.a(int value);

  @ConfigReadable(name: 'same')
  Inner.b(int value);
}
