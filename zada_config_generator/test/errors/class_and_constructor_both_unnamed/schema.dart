import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner {
  @ConfigSchema()
  Inner(int value);
}
