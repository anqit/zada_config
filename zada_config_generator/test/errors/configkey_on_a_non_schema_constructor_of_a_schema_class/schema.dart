import 'package:zada_config/zada_config.dart';

class Choice {
  @ConfigSchema()
  Choice(int value);

  Choice.other(@ConfigKey('v') int value);
}
