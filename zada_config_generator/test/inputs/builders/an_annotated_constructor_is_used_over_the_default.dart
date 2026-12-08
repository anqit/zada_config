import 'package:zada_config/zada_config.dart';

class Choice {
  final int value;

  Choice(this.value);

  @ConfigReadable()
  Choice.fromText(String text) : value = int.parse(text);
}
