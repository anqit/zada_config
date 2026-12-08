import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'same')
class Inner {
  @ConfigReadable(name: 'same')
  Inner(int value);
}
