import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner {
  @ConfigReadable()
  Inner(int value);
}
