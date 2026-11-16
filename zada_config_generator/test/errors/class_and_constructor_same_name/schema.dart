import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'same')
class Inner {
  @ConfigSchema(name: 'same')
  Inner(int value);
}
