import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Token {
  Token._(this.value);

  factory Token.parse(String raw) => Token._(raw.trim());

  final String value;
}
