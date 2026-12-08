import 'package:zada_config/zada_config.dart';

class Choice {
  @ConfigReadable()
  Choice(int value);

  Choice.other(@ConfigName('v') @ConfigField(required: true) int value);
}
