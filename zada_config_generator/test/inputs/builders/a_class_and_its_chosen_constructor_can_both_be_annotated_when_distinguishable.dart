import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner {
  @ConfigReadable(name: 'other')
  Inner(int value);
}
