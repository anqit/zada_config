import 'package:zada_config/zada_config.dart';

class Inner {
  @ConfigSchema(name: 'same')
  Inner.a(int value);

  @ConfigSchema(name: 'same')
  Inner.b(int value);
}
